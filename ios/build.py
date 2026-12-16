import os, plistlib, shutil, subprocess, zipfile
from PIL import Image, ImageDraw
SDK = os.path.abspath(os.environ.get("IOS_SDK", "iPhoneOS26.2.sdk"))
os.chdir(os.path.dirname(os.path.abspath(__file__)))
app = "build/Payload/Nicotine.app"
shutil.rmtree("build", ignore_errors=True); os.makedirs(app)
subprocess.run(["clang", "-target", "arm64-apple-ios15.0", "-isysroot", SDK, "-iframework", SDK + "/System/Library/SubFrameworks", "-F", SDK + "/System/Library/SubFrameworks", "-fobjc-arc", "-Os",
    "-Wall", "-Wno-unused-parameter", "-fuse-ld=lld", "-Wl,-adhoc_codesign", "-Wno-unguarded-availability-new", "main.m", "pod.m", "glass.m", "room.m", "tools.m", "house.m", "-o", app + "/Nicotine",
    "-framework", "Foundation", "-framework", "UIKit", "-framework", "CoreGraphics", "-framework", "QuartzCore", "-framework", "AVFAudio", "-framework", "UniformTypeIdentifiers"], check=True)
# icon: a speaker seen from above with its light ring
S = 1024
im = Image.new("RGB", (S, S), (16, 18, 24)); d = ImageDraw.Draw(im)
for r, c in ((380, (38, 42, 54)), (230, (88, 166, 255)), (175, (38, 42, 54)), (70, (235, 240, 250))):
    d.ellipse((S/2-r, S/2-r, S/2+r, S/2+r), fill=c)
icons = {"AppIcon60x60@2x.png": 120, "AppIcon60x60@3x.png": 180, "AppIcon76x76@2x~ipad.png": 152}
for n, px in icons.items(): im.resize((px, px), Image.LANCZOS).save(f"{app}/{n}")
info = dict(
    CFBundleExecutable="Nicotine", CFBundleIdentifier="com.stefan.nicotineremote",
    CFBundleName="Nicotine", CFBundleDisplayName="Nicotine", CFBundlePackageType="APPL",
    CFBundleShortVersionString="4.0", CFBundleVersion="6", CFBundleInfoDictionaryVersion="6.0",
    CFBundleSupportedPlatforms=["iPhoneOS"], DTPlatformName="iphoneos", DTPlatformVersion="26.2", DTSDKName="iphoneos26.2",
    UIApplicationSceneManifest={"UIApplicationSupportsMultipleScenes": False, "UISceneConfigurations": {
        "UIWindowSceneSessionRoleApplication": [{"UISceneConfigurationName": "Main", "UISceneDelegateClassName": "SceneDelegate"}]}}, MinimumOSVersion="15.0",
    LSRequiresIPhoneOS=True, UIDeviceFamily=[1, 2], UILaunchScreen={},
    UISupportedInterfaceOrientations=["UIInterfaceOrientationPortrait",
        "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"],
    CFBundleIcons={"CFBundlePrimaryIcon": {"CFBundleIconFiles": ["AppIcon60x60"]}},
    **{"CFBundleIcons~ipad": {"CFBundlePrimaryIcon": {"CFBundleIconFiles": ["AppIcon60x60", "AppIcon76x76"]}},
       "UISupportedInterfaceOrientations~ipad": ["UIInterfaceOrientationPortrait", "UIInterfaceOrientationPortraitUpsideDown",
        "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"]},
    NSLocalNetworkUsageDescription="Finds your Nicotine HomePods and opens their control page.",
    NSBonjourServices=["_airplay._tcp"],
    NSAppTransportSecurity={"NSAllowsArbitraryLoads": True})
plistlib.dump(info, open(app + "/Info.plist", "wb"), fmt=plistlib.FMT_BINARY)
with zipfile.ZipFile("Nicotine.ipa", "w", zipfile.ZIP_DEFLATED) as z:
    for f in sorted(os.listdir(app)):
        z.write(f"{app}/{f}", f"Payload/Nicotine.app/{f}")
