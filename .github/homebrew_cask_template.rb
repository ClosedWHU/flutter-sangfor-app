cask "sangfor-connect" do
  version "VERSION"

  on_macos do
    arch arm: "arm64", intel: "amd64"

    sha256 arm:   "ARM_SHA256",
           intel: "AMD_SHA256"

    url "https://github.com/ClosedWHU/flutter-sangfor-app/releases/download/v#{version}/Sangfor-#{version}-macos-#{arch}.dmg"
  end

  name "Sangfor Connect"
  desc "Open-source aTrust and EasyConnect client"
  homepage "https://github.com/ClosedWHU/flutter-sangfor-app"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on :macos

  app "Sangfor Connect.app"

  postflight_steps do
    run "/usr/bin/xattr",
        args:           ["-rd", "com.apple.quarantine", "{{appdir}}/Sangfor Connect.app"],
        writable_paths: ["Sangfor Connect.app"],
        writable_base:  :appdir
  end

  uninstall quit: "com.follow.clash"

  zap trash: [
    "~/Library/Application Support/com.follow.clash",
    "~/Library/Caches/com.follow.clash",
    "~/Library/Preferences/com.follow.clash.plist",
    "~/Library/Saved Application State/com.follow.clash.savedState",
  ]
end
