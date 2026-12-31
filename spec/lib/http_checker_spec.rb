require "rails_helper"

RSpec.describe LinkChecker::UriChecker::HttpChecker do
  let(:uri) { URI("http://example.invalid/") }
  subject { described_class.new(uri) }
  it "should not throw an exception if the response is nil" do
    allow(subject).to receive(:make_request).with(:get).and_return(nil)
    expect { subject.call }.not_to raise_error
  end

  context "a suspicious domain is passed" do
    before { SuspiciousDomain.destroy_all }
    let(:uri) { URI("http://malicious.example.com/foo") }
    subject { described_class.new(uri) }

    it "should not request the URI if it is a suspicious domain" do
      SuspiciousDomain.create!(domain: "malicious.example.com")
      expect(subject).not_to receive(:make_request)
      report = subject.call
      expect(report.problems).to match([LinkChecker::UriChecker::SuspiciousDomain])
    end
  end

  describe "third party tracking URLs" do
    [
      "https://nam12.safelinks.protection.outlook.com/?url=https%3A%2F%2Fwww.gov.uk&data=abc",
      "https://protection.outlook.com/?url=x",
      "https://t.co/abc123",
      "https://l.facebook.com/l.php?u=https%3A%2F%2Fwww.gov.uk",
      "https://lm.facebook.com/l.php?u=https%3A%2F%2Fwww.gov.uk",
      "https://lnkd.in/abc123",
      "https://T.CO/abc123",
    ].each do |url|
      it "reports #{url} as an error without requesting it" do
        checker = described_class.new(URI(url))
        expect(checker).not_to receive(:make_request)

        report = checker.call

        expect(report.problems).to match([LinkChecker::UriChecker::ThirdPartyTrackingUrl])
        expect(report.problems.first.type).to eq(:error)
        expect(report.errors).not_to be_empty
        expect(report.warnings).to be_empty
        expect(report.danger).to be_empty
      end
    end

    %w[
      https://nott.co/abc
      https://outlook.com/
      https://notprotection.outlook.com/
      https://www.facebook.com/
      https://www.gov.uk/t.co
    ].each do |url|
      it "does not report #{url}" do
        checker = described_class.new(URI(url))
        allow(checker).to receive(:make_request).with(:get).and_return(nil)

        report = checker.call

        expect(report.problems.grep(LinkChecker::UriChecker::ThirdPartyTrackingUrl)).to be_empty
      end
    end
  end

  describe "#sanitised_location_header" do
    def response_with_location(location)
      faraday_env = Faraday::Env.from(
        method: :get,
        status: 301,
        response_headers: Faraday::Utils::Headers.new({ "location" => location }),
      )
      response = Faraday::Response.new
      response.finish(faraday_env)
      response
    end

    it "returns a valid header unchanged" do
      location = "/recherche?q=caf%C3%A9"
      expect(subject.send(:sanitised_location_header, response_with_location(location))).to eq(location)
    end

    it "returns nil when there is no location header" do
      expect(subject.send(:sanitised_location_header, response_with_location(nil))).to be_nil
    end

    it "percent-encodes invalid UTF-8 bytes in the header" do
      location = "/recherche?q=caf\xE9".dup.force_encoding(Encoding::UTF_8)
      expect(subject.send(:sanitised_location_header, response_with_location(location))).to eq("/recherche?q=caf%E9")
    end

    it "handles binary-tagged headers, as net/http delivers them" do
      location = "/recherche?q=caf\xE9".dup.force_encoding(Encoding::ASCII_8BIT)
      expect(subject.send(:sanitised_location_header, response_with_location(location))).to eq("/recherche?q=caf%E9")
    end
  end
end
