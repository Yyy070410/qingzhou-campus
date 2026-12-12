#!/usr/bin/env python3
"""
配置由 `flutter create --org com.qingzhou --project-name qingzhou_campus --platforms=android,ios`
生成的纯净原生工程（Android + iOS），绝不继承任何第三方遗留壳代码。
"""
import os
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def patch_android_manifest():
    manifest_path = ROOT / "android/app/src/main/AndroidManifest.xml"
    if not manifest_path.exists():
        raise FileNotFoundError(f"Missing {manifest_path}")
    text = manifest_path.read_text(encoding="utf-8")

    # 1. 确保 INTERNET 权限
    if "android.permission.INTERNET" not in text:
        text = text.replace(
            "<manifest ",
            '<manifest ',
            1,
        )
        text = re.sub(
            r"(<manifest[^>]*>)",
            r'\1\n    <uses-permission android:name="android.permission.INTERNET"/>',
            text,
            count=1,
        )

    # 2. 设置应用名与明文 HTTP 支持（兼容部分高校内网教务）
    text = re.sub(r'android:label="[^"]*"', 'android:label="轻舟校园"', text)
    if "android:usesCleartextTraffic" not in text:
        text = text.replace(
            "<application",
            '<application\n        android:usesCleartextTraffic="true"',
            1,
        )

    # 3. 追加 <queries> 以支持可选外部跳转与链接打开
    extra_queries = """
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="https" />
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="http" />
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="taobao" />
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="cainiao" />
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="openapp.jdmobile" />
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="pinduoduo" />
        </intent>
"""
    if "<queries>" in text:
        if 'android:scheme="taobao"' not in text:
            text = text.replace("</queries>", extra_queries + "    </queries>", 1)
    else:
        text = text.replace("</manifest>", f"    <queries>{extra_queries}    </queries>\n</manifest>", 1)

    manifest_path.write_text(text, encoding="utf-8")
    print(f"[setup_native] Patched {manifest_path}")


def patch_android_gradle():
    groovy_path = ROOT / "android/app/build.gradle"
    kts_path = ROOT / "android/app/build.gradle.kts"

    if groovy_path.exists():
        text = groovy_path.read_text(encoding="utf-8")
        # 统一 applicationId 为 com.qingzhou.campus
        text = re.sub(
            r'applicationId\s*=?\s*"[^"]+"',
            'applicationId = "com.qingzhou.campus"',
            text,
        )
        # 确保 minSdk >= 21（flutter_inappwebview / flutter_secure_storage 要求）
        text = re.sub(
            r"minSdk\s*=?\s*flutter\.minSdkVersion",
            "minSdk = 21",
            text,
        )
        text = re.sub(
            r"minSdkVersion\s+flutter\.minSdkVersion",
            "minSdkVersion 21",
            text,
        )

        # 注入可选 release 签名支持（必须放在 plugins {} 块之后、android {} 之前）
        if "key.properties" not in text:
            keystore_header = """def keystoreProperties = new Properties()
def keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystorePropertiesFile.withReader("UTF-8") { reader ->
        keystoreProperties.load(reader)
    }
}

android {"""
            text = re.sub(r"\bandroid\s*\{", keystore_header, text, count=1)
            signing_block = """
    signingConfigs {
        release {
            if (keystorePropertiesFile.exists()) {
                keyAlias keystoreProperties.getProperty("keyAlias")
                keyPassword keystoreProperties.getProperty("keyPassword")
                storeFile file(keystoreProperties.getProperty("storeFile"))
                storePassword keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = keystorePropertiesFile.exists()
                ? signingConfigs.release
                : signingConfigs.debug
        }
    }
"""
            text = re.sub(
                r"buildTypes\s*\{[\s\S]*?signingConfig\s*=?\s*signingConfigs\.debug[\s\S]*?\}\s*\}",
                signing_block.strip(),
                text,
                count=1,
            )

        groovy_path.write_text(text, encoding="utf-8")
        print(f"[setup_native] Patched {groovy_path}")

    elif kts_path.exists():
        text = kts_path.read_text(encoding="utf-8")
        text = re.sub(
            r'applicationId\s*=\s*"[^"]+"',
            'applicationId = "com.qingzhou.campus"',
            text,
        )
        text = re.sub(
            r"minSdk\s*=\s*flutter\.minSdkVersion",
            "minSdk = 21",
            text,
        )
        kts_path.write_text(text, encoding="utf-8")
        print(f"[setup_native] Patched {kts_path}")


def patch_ios():
    info_plist = ROOT / "ios/Runner/Info.plist"
    if info_plist.exists():
        text = info_plist.read_text(encoding="utf-8")
        text = re.sub(
            r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)",
            r"\1轻舟校园\2",
            text,
        )
        extra_keys = """
	<key>NSAppTransportSecurity</key>
	<dict>
		<key>NSAllowsArbitraryLoads</key>
		<true/>
		<key>NSAllowsArbitraryLoadsInWebContent</key>
		<true/>
	</dict>
	<key>LSApplicationQueriesSchemes</key>
	<array>
		<string>taobao</string>
		<string>cainiao</string>
		<string>openapp.jdmobile</string>
		<string>pinduoduo</string>
	</array>
"""
        if "NSAppTransportSecurity" not in text:
            text = text.replace("</dict>\n</plist>", extra_keys + "</dict>\n</plist>", 1)
        info_plist.write_text(text, encoding="utf-8")
        print(f"[setup_native] Patched {info_plist}")

    pbxproj = ROOT / "ios/Runner.xcodeproj/project.pbxproj"
    if pbxproj.exists():
        text = pbxproj.read_text(encoding="utf-8")
        text = re.sub(
            r"PRODUCT_BUNDLE_IDENTIFIER\s*=\s*com\.qingzhou\.qingzhouCampus;",
            "PRODUCT_BUNDLE_IDENTIFIER = com.qingzhou.campus;",
            text,
        )
        text = re.sub(
            r"IPHONEOS_DEPLOYMENT_TARGET\s*=\s*12\.0;",
            "IPHONEOS_DEPLOYMENT_TARGET = 13.0;",
            text,
        )
        pbxproj.write_text(text, encoding="utf-8")
        print(f"[setup_native] Patched {pbxproj}")

    podfile = ROOT / "ios/Podfile"
    podfile_content = """# Uncomment this line to define a global platform for your project
platform :ios, '13.0'

# CocoaPods analytics sends network stats synchronously affecting flutter build latency.
ENV['COCOAPODS_DISABLE_STATS'] = 'true'

project 'Runner', {
  'Debug' => :debug,
  'Profile' => :release,
  'Release' => :release,
}

def flutter_root
  generated_xcode_build_settings_path = File.expand_path(File.join('..', 'Flutter', 'Generated.xcconfig'), __FILE__)
  unless File.exist?(generated_xcode_build_settings_path)
    raise "#{generated_xcode_build_settings_path} must exist. If you're running pod install manually, make sure flutter pub get is executed first"
  end

  File.foreach(generated_xcode_build_settings_path) do |line|
    matches = line.match(/FLUTTER_ROOT\\=(.*)/)
    return matches[1].strip if matches
  end
  raise "FLUTTER_ROOT not found in #{generated_xcode_build_settings_path}. Try deleting Generated.xcconfig, then run flutter pub get"
end

require File.expand_path(File.join('packages', 'flutter_tools', 'bin', 'podhelper'), flutter_root)

flutter_ios_podfile_setup

target 'Runner' do
  use_frameworks!
  use_modular_headers!

  flutter_install_all_ios_pods File.dirname(File.realpath(__FILE__))
  target 'RunnerTests' do
    inherit! :search_paths
  end
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    flutter_additional_ios_build_settings(target)
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '13.0'
    end
  end
end
"""
    if podfile.parent.exists():
        podfile.write_text(podfile_content, encoding="utf-8")
        print(f"[setup_native] Wrote {podfile}")


if __name__ == "__main__":
    patch_android_manifest()
    patch_android_gradle()
    patch_ios()
    print("[setup_native] Native configuration complete.")
