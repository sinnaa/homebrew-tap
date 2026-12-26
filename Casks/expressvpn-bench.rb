require "json"

# Downloads release assets from a private GitHub repository using either
# HOMEBREW_GITHUB_API_TOKEN or an authenticated `gh` CLI session.
class ExpressVPNBenchPrivateReleaseStrategy < CurlDownloadStrategy
  def initialize(url, name, version, **meta)
    super
    parse_url_pattern
    resolve_github_token
  end

  def parse_url_pattern
    match = url.match(%r{https://github\.com/([^/]+)/([^/]+)/releases/download/([^/]+)/(.+)})
    raise CurlDownloadStrategyError, "Invalid GitHub release URL: #{url}" unless match

    @owner, @repo, @tag, @filename = match.captures
  end

  def resolve_github_token
    @github_token = ENV["HOMEBREW_GITHUB_API_TOKEN"]
    if @github_token.nil? || @github_token.empty?
      gh = ["gh", "/opt/homebrew/bin/gh", "/usr/local/bin/gh"].find { |p| system("command -v #{p} >/dev/null 2>&1") }
      @github_token = Utils.popen_read(gh, "auth", "token").strip if gh
    end
    return unless @github_token.nil? || @github_token.empty?

    raise CurlDownloadStrategyError,
          "Private release requires HOMEBREW_GITHUB_API_TOKEN or an authenticated `gh` CLI session."
  end

  def resolve_asset_id
    api_url = "https://api.github.com/repos/#{@owner}/#{@repo}/releases/tags/#{@tag}"
    output = Utils.popen_read(
      "curl", "-sfL",
      "-H", "Authorization: token #{@github_token}",
      "-H", "Accept: application/vnd.github+json",
      api_url
    )
    release = JSON.parse(output)
    asset = release.fetch("assets", []).find { |a| a["name"] == @filename }
    raise CurlDownloadStrategyError, "Asset '#{@filename}' not found in release #{@tag}." unless asset

    asset["id"]
  end

  def _fetch(url:, resolved_url:, timeout:)
    asset_id = resolve_asset_id
    download_url = "https://api.github.com/repos/#{@owner}/#{@repo}/releases/assets/#{asset_id}"
    curl_download(
      download_url,
      "--header", "Authorization: token #{@github_token}",
      "--header", "Accept: application/octet-stream",
      to: temporary_path,
      timeout: timeout
    )
  end
end

cask "expressvpn-bench" do
  version "2.5.0"
  sha256 "8076854e2a2189db75657d6c0085101dbbce3095352dc671bbe0bfbabd197aae"

  url "https://github.com/sinnaa/expressvpn-bench/releases/download/v#{version}/ExpressVPNBench-v#{version}-arm64.zip",
      using: ExpressVPNBenchPrivateReleaseStrategy
  name "ExpressVPN Bench"
  desc "Lightweight macOS ExpressVPN DPI benchmark and menu bar Smart Connect utility"
  homepage "https://github.com/sinnaa/expressvpn-bench"

  depends_on arch: :arm64
  depends_on macos: ">= :tahoe"

  app "ExpressVPNBench.app"

  zap trash: [
    "~/Library/Application Support/ExpressVPNBench",
    "~/Library/Preferences/com.local.ExpressVPNBench.plist",
  ]

  caveats <<~EOS
    This cask downloads from a private GitHub repository (`sinnaa/expressvpn-bench`).
    Ensure `gh auth login` is active or `HOMEBREW_GITHUB_API_TOKEN` is set before installing.

    Note: The app is ad-hoc signed; if Gatekeeper blocks first launch, run:
      xattr -dr com.apple.quarantine "/Applications/ExpressVPNBench.app"
  EOS
end
