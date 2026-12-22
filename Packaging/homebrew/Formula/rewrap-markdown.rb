class RewrapMarkdown < Formula
  desc "Reflow Markdown prose while preserving its structure"
  homepage "https://github.com/sethdill/rewrap_markdown"
  url "https://github.com/sethdill/rewrap_markdown/archive/3f6f1ad167af6b061b55a7e0e88aeb19c577475d.tar.gz"
  version "0.5.2"
  sha256 "ef075e2a48590e6a10f2b6cb6f0fbe8330c6d85a1584f56d215984716a2e827f"
  license "Apache-2.0"

  on_linux do
    depends_on "swift"
  end

  def install
    if OS.mac?
      # Use the standalone swiftc build to avoid nesting SwiftPM's sandbox.
      system "make", "install-cli", "CLT_SWIFT_58=1", "INSTALL_BIN_DIR=#{bin}"
    else
      system "swift", "build", "--configuration", "release", "--disable-sandbox"
      bin.install ".build/release/rewrap-markdown"
    end
    prefix.install "LICENSE", "NOTICE"
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/rewrap-markdown --version")
    assert_equal "alpha beta\ngamma delta\n", pipe_output("#{bin}/rewrap-markdown 12", "alpha beta gamma delta\n")
    assert_equal "alpha beta gamma delta\n",
                 pipe_output("#{bin}/rewrap-markdown --unwrap", "alpha beta\ngamma delta\n")
    message = "Keep this subject intact\n\nalpha beta gamma delta\n\nSigned-off-by: Test User <test@example.com>\n"
    expected = "Keep this subject intact\n\nalpha beta\ngamma delta\n\nSigned-off-by: Test User <test@example.com>\n"
    assert_equal expected, pipe_output("#{bin}/rewrap-markdown --commit 12", message)
  end
end
