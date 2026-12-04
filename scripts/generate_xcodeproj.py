#!/usr/bin/env python3
"""Generates DashProfit.xcodeproj (project.pbxproj and the shared scheme), Xcode 16 format with
synchronized folders. Usage: python3 scripts/generate_xcodeproj.py <repository root>

New source files need no project change: the DashProfit, Shared, DashProfitBroadcast and
DashProfitTests folders are synchronized. Edit this script for build settings, packages,
Info.plist keys or targets, then run it and commit the regenerated project."""
import hashlib
import os
import sys

root = sys.argv[1]

def oid(name):
    return hashlib.md5(name.encode()).hexdigest()[:24].upper()

I = {k: oid("dashprofit." + k) for k in [
    "project", "mainGroup", "productsGroup", "configGroup",
    "syncApp", "syncShared", "syncExt", "syncTests",
    "appProduct", "extProduct", "testsProduct",
    "fr_signing", "fr_appInfo", "fr_extInfo", "fr_appEnt", "fr_extEnt", "fr_noGroupEnt",
    "localPkg", "pkgDepApp", "pkgDepExt", "bf_pkgApp", "bf_pkgExt", "bf_embedExt",
    "gmaPkg", "umpPkg", "pkgDepGMA", "pkgDepUMP", "bf_gma", "bf_ump",
    "t_app", "t_ext", "t_tests",
    "app_sources", "app_frameworks", "app_resources", "app_embed",
    "ext_sources", "ext_frameworks", "ext_resources",
    "tests_sources", "tests_frameworks", "tests_resources",
    "dep_app_ext", "proxy_app_ext", "dep_tests_app", "proxy_tests_app",
    "cl_project", "cl_app", "cl_ext", "cl_tests",
    "bc_project_debug", "bc_project_release", "bc_app_debug", "bc_app_release",
    "bc_ext_debug", "bc_ext_release", "bc_tests_debug", "bc_tests_release",
]}

def settings_block(d, indent=4):
    pad = "\t" * indent
    lines = []
    for key in sorted(d):
        value = d[key]
        if isinstance(value, list):
            items = "".join(f"{pad}\t{q(v)},\n" for v in value)
            lines.append(f"{pad}{key} = (\n{items}{pad});")
        else:
            lines.append(f"{pad}{key} = {q(value)};")
    return "\n".join(lines)

def q(v):
    v = str(v)
    safe = all(c.isalnum() or c in "._/" for c in v) and v != ""
    if safe and not v.startswith("$"):
        return v
    return '"' + v.replace('\\', '\\\\').replace('"', '\\"') + '"'

project_common = {
    "ALWAYS_SEARCH_USER_PATHS": "NO",
    "ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS": "YES",
    "CLANG_ANALYZER_NONNULL": "YES",
    "CLANG_CXX_LANGUAGE_STANDARD": "gnu++20",
    "CLANG_ENABLE_MODULES": "YES",
    "CLANG_ENABLE_OBJC_ARC": "YES",
    "CLANG_ENABLE_OBJC_WEAK": "YES",
    "CLANG_WARN_BLOCK_CAPTURE_AUTORELEASING": "YES",
    "CLANG_WARN_BOOL_CONVERSION": "YES",
    "CLANG_WARN_COMMA": "YES",
    "CLANG_WARN_CONSTANT_CONVERSION": "YES",
    "CLANG_WARN_DIRECT_OBJC_ISA_USAGE": "YES_ERROR",
    "CLANG_WARN_DOCUMENTATION_COMMENTS": "YES",
    "CLANG_WARN_EMPTY_BODY": "YES",
    "CLANG_WARN_ENUM_CONVERSION": "YES",
    "CLANG_WARN_INFINITE_RECURSION": "YES",
    "CLANG_WARN_INT_CONVERSION": "YES",
    "CLANG_WARN_OBJC_ROOT_CLASS": "YES_ERROR",
    "CLANG_WARN_UNREACHABLE_CODE": "YES",
    "CLANG_WARN__DUPLICATE_METHOD_MATCH": "YES",
    "COPY_PHASE_STRIP": "NO",
    "ENABLE_STRICT_OBJC_MSGSEND": "YES",
    "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
    "GCC_C_LANGUAGE_STANDARD": "gnu17",
    "GCC_NO_COMMON_BLOCKS": "YES",
    "GCC_WARN_64_TO_32_BIT_CONVERSION": "YES",
    "GCC_WARN_ABOUT_RETURN_TYPE": "YES_ERROR",
    "GCC_WARN_UNDECLARED_SELECTOR": "YES",
    "GCC_WARN_UNINITIALIZED_AUTOS": "YES_AGGRESSIVE",
    "GCC_WARN_UNUSED_FUNCTION": "YES",
    "GCC_WARN_UNUSED_VARIABLE": "YES",
    "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
    "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES",
    "MTL_FAST_MATH": "YES",
    "SDKROOT": "iphoneos",
    "SWIFT_VERSION": "5.0",
}
project_debug = dict(project_common, **{
    "DEBUG_INFORMATION_FORMAT": "dwarf",
    "ENABLE_TESTABILITY": "YES",
    "GCC_DYNAMIC_NO_PIC": "NO",
    "GCC_OPTIMIZATION_LEVEL": "0",
    "GCC_PREPROCESSOR_DEFINITIONS": ["DEBUG=1", "$(inherited)"],
    "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE",
    "ONLY_ACTIVE_ARCH": "YES",
    "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)",
    "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
})
project_release = dict(project_common, **{
    "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
    "ENABLE_NS_ASSERTIONS": "NO",
    "MTL_ENABLE_DEBUG_INFO": "NO",
    "SWIFT_COMPILATION_MODE": "wholemodule",
    "VALIDATE_PRODUCT": "YES",
})

app_settings = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
    "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
    "CODE_SIGN_ENTITLEMENTS": "$(DASHPROFIT_APP_ENTITLEMENTS)",
    "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": "1",
    "ENABLE_PREVIEWS": "YES",
    "GENERATE_INFOPLIST_FILE": "YES",
    "INFOPLIST_FILE": "Config/DashProfit-Info.plist",
    "INFOPLIST_KEY_CFBundleDisplayName": "Gigvanta",
    "INFOPLIST_KEY_ITSAppUsesNonExemptEncryption": "NO",
    "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.productivity",
    "INFOPLIST_KEY_NSLocationAlwaysAndWhenInUseUsageDescription": "Always access lets Gigvanta detect work drives automatically and keep recording a trip if iOS closes the app. Locations stay on this iPhone.",
    "INFOPLIST_KEY_NSUserTrackingUsageDescription": "Lets Google AdMob show more relevant ads in the free plan. Gigvanta never shares your earnings, trips, locations or screenshots.",
    "INFOPLIST_KEY_NSLocationWhenInUseUsageDescription": "Gigvanta uses your location to record the business miles of trips you start, and when you tap Use My Current Location. Locations stay on this iPhone.",
    "INFOPLIST_KEY_UIApplicationSceneManifest_Generation": "YES",
    "INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents": "YES",
    "INFOPLIST_KEY_UILaunchScreen_Generation": "YES",
    "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone": "UIInterfaceOrientationPortrait",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"],
    "MARKETING_VERSION": "1.0",
    "PRODUCT_BUNDLE_IDENTIFIER": "$(DASHPROFIT_BUNDLE_ID_PREFIX).dashprofit",
    "PRODUCT_NAME": "$(TARGET_NAME)",
    "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
    "SUPPORTS_MACCATALYST": "NO",
    "SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD": "NO",
    "SUPPORTS_XR_DESIGNED_FOR_IPHONE_IPAD": "NO",
    "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) $(DASHPROFIT_EXTRA_CONDITIONS)",
    "SWIFT_EMIT_LOC_STRINGS": "YES",
    "TARGETED_DEVICE_FAMILY": "1",
}
ext_settings = {
    "APPLICATION_EXTENSION_API_ONLY": "YES",
    "CODE_SIGN_ENTITLEMENTS": "$(DASHPROFIT_EXTENSION_ENTITLEMENTS)",
    "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": "1",
    "GENERATE_INFOPLIST_FILE": "YES",
    "INFOPLIST_FILE": "Config/DashProfitBroadcast-Info.plist",
    "INFOPLIST_KEY_CFBundleDisplayName": "Gigvanta Live Scan",
    "INFOPLIST_KEY_NSHumanReadableCopyright": "",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"],
    "MARKETING_VERSION": "1.0",
    "PRODUCT_BUNDLE_IDENTIFIER": "$(DASHPROFIT_BUNDLE_ID_PREFIX).dashprofit.broadcast",
    "PRODUCT_NAME": "$(TARGET_NAME)",
    "SKIP_INSTALL": "YES",
    "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
    "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DASHPROFIT_EXTENSION $(inherited)",
    "SWIFT_EMIT_LOC_STRINGS": "YES",
    "TARGETED_DEVICE_FAMILY": "1",
}
tests_settings = {
    "BUNDLE_LOADER": "$(TEST_HOST)",
    "CODE_SIGN_STYLE": "Automatic",
    "CURRENT_PROJECT_VERSION": "1",
    "GENERATE_INFOPLIST_FILE": "YES",
    "MARKETING_VERSION": "1.0",
    "PRODUCT_BUNDLE_IDENTIFIER": "$(DASHPROFIT_BUNDLE_ID_PREFIX).dashprofit.tests",
    "PRODUCT_NAME": "$(TARGET_NAME)",
    "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
    "SWIFT_EMIT_LOC_STRINGS": "NO",
    "TARGETED_DEVICE_FAMILY": "1",
    "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/DashProfit.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/DashProfit",
}

def build_config(key, name, settings, base=None):
    base_line = f"\t\t\tbaseConfigurationReference = {I[base]} /* Signing.xcconfig */;\n" if base else ""
    return (f"\t\t{I[key]} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n{base_line}"
            f"\t\t\tbuildSettings = {{\n{settings_block(settings)}\n\t\t\t}};\n\t\t\tname = {name};\n\t\t}};\n")

REMOTE = [
    # (package key, product dependency key, build file key, product, repository, minimum version)
    ("gmaPkg", "pkgDepGMA", "bf_gma", "GoogleMobileAds", "https://github.com/googleads/swift-package-manager-google-mobile-ads.git", "12.0.0"),
    ("umpPkg", "pkgDepUMP", "bf_ump", "GoogleUserMessagingPlatform", "https://github.com/googleads/swift-package-manager-google-user-messaging-platform.git", "3.0.0"),
]
def repo_name(url):
    return url.rstrip("/").split("/")[-1].removesuffix(".git")

out = []
w = out.append
w("// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 77;\n\tobjects = {\n\n")

w("/* Begin PBXBuildFile section */\n")
w(f"\t\t{I['bf_embedExt']} /* DashProfitBroadcast.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {I['extProduct']} /* DashProfitBroadcast.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};\n")
w(f"\t\t{I['bf_pkgApp']} /* DashProfitCore in Frameworks */ = {{isa = PBXBuildFile; productRef = {I['pkgDepApp']} /* DashProfitCore */; }};\n")
w(f"\t\t{I['bf_pkgExt']} /* DashProfitCore in Frameworks */ = {{isa = PBXBuildFile; productRef = {I['pkgDepExt']} /* DashProfitCore */; }};\n")
for pkg, dep, bf, product, url, version in REMOTE:
    w(f"\t\t{I[bf]} /* {product} in Frameworks */ = {{isa = PBXBuildFile; productRef = {I[dep]} /* {product} */; }};\n")
w("/* End PBXBuildFile section */\n\n")

w("/* Begin PBXContainerItemProxy section */\n")
for proxy, target, name in [("proxy_app_ext", "t_ext", "DashProfitBroadcast"), ("proxy_tests_app", "t_app", "DashProfit")]:
    w(f"\t\t{I[proxy]} /* PBXContainerItemProxy */ = {{\n\t\t\tisa = PBXContainerItemProxy;\n\t\t\tcontainerPortal = {I['project']} /* Project object */;\n\t\t\tproxyType = 1;\n\t\t\tremoteGlobalIDString = {I[target]};\n\t\t\tremoteInfo = {name};\n\t\t}};\n")
w("/* End PBXContainerItemProxy section */\n\n")

w("/* Begin PBXCopyFilesBuildPhase section */\n")
w(f"\t\t{I['app_embed']} /* Embed Foundation Extensions */ = {{\n\t\t\tisa = PBXCopyFilesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tdstPath = \"\";\n\t\t\tdstSubfolderSpec = 13;\n\t\t\tfiles = (\n\t\t\t\t{I['bf_embedExt']} /* DashProfitBroadcast.appex in Embed Foundation Extensions */,\n\t\t\t);\n\t\t\tname = \"Embed Foundation Extensions\";\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
w("/* End PBXCopyFilesBuildPhase section */\n\n")

w("/* Begin PBXFileReference section */\n")
w(f"\t\t{I['appProduct']} /* DashProfit.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = DashProfit.app; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
w(f"\t\t{I['extProduct']} /* DashProfitBroadcast.appex */ = {{isa = PBXFileReference; explicitFileType = \"wrapper.app-extension\"; includeInIndex = 0; path = DashProfitBroadcast.appex; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
w(f"\t\t{I['testsProduct']} /* DashProfitTests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = DashProfitTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
for key, name, ftype in [
    ("fr_signing", "Signing.xcconfig", "text.xcconfig"),
    ("fr_appInfo", "DashProfit-Info.plist", "text.plist.xml"),
    ("fr_extInfo", "DashProfitBroadcast-Info.plist", "text.plist.xml"),
    ("fr_appEnt", "DashProfit.entitlements", "text.plist.entitlements"),
    ("fr_extEnt", "DashProfitBroadcast.entitlements", "text.plist.entitlements"),
    ("fr_noGroupEnt", "NoAppGroup.entitlements", "text.plist.entitlements"),
]:
    w(f"\t\t{I[key]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {ftype}; path = {q(name)}; sourceTree = \"<group>\"; }};\n")
w("/* End PBXFileReference section */\n\n")

w("/* Begin PBXFileSystemSynchronizedRootGroup section */\n")
for key, path in [("syncApp", "DashProfit"), ("syncShared", "Shared"), ("syncExt", "DashProfitBroadcast"), ("syncTests", "DashProfitTests")]:
    w(f"\t\t{I[key]} /* {path} */ = {{\n\t\t\tisa = PBXFileSystemSynchronizedRootGroup;\n\t\t\tpath = {path};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
w("/* End PBXFileSystemSynchronizedRootGroup section */\n\n")

w("/* Begin PBXFrameworksBuildPhase section */\n")
remote_files = [(bf, product) for pkg, dep, bf, product, url, version in REMOTE]
for key, files in [("app_frameworks", [("bf_pkgApp", "DashProfitCore")] + remote_files), ("ext_frameworks", [("bf_pkgExt", "DashProfitCore")]), ("tests_frameworks", [])]:
    file_lines = "".join(f"\t\t\t\t{I[f]} /* {n} in Frameworks */,\n" for f, n in files)
    w(f"\t\t{I[key]} /* Frameworks */ = {{\n\t\t\tisa = PBXFrameworksBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n{file_lines}\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
w("/* End PBXFrameworksBuildPhase section */\n\n")

w("/* Begin PBXGroup section */\n")
w(f"\t\t{I['mainGroup']} = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n"
  f"\t\t\t\t{I['syncApp']} /* DashProfit */,\n\t\t\t\t{I['syncShared']} /* Shared */,\n\t\t\t\t{I['syncExt']} /* DashProfitBroadcast */,\n"
  f"\t\t\t\t{I['syncTests']} /* DashProfitTests */,\n\t\t\t\t{I['configGroup']} /* Config */,\n\t\t\t\t{I['productsGroup']} /* Products */,\n"
  f"\t\t\t);\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
w(f"\t\t{I['productsGroup']} /* Products */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n"
  f"\t\t\t\t{I['appProduct']} /* DashProfit.app */,\n\t\t\t\t{I['extProduct']} /* DashProfitBroadcast.appex */,\n\t\t\t\t{I['testsProduct']} /* DashProfitTests.xctest */,\n"
  f"\t\t\t);\n\t\t\tname = Products;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
config_children = "".join(f"\t\t\t\t{I[k]} /* {n} */,\n" for k, n in [
    ("fr_signing", "Signing.xcconfig"), ("fr_appInfo", "DashProfit-Info.plist"), ("fr_extInfo", "DashProfitBroadcast-Info.plist"),
    ("fr_appEnt", "DashProfit.entitlements"), ("fr_extEnt", "DashProfitBroadcast.entitlements"), ("fr_noGroupEnt", "NoAppGroup.entitlements")])
w(f"\t\t{I['configGroup']} /* Config */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n{config_children}\t\t\t);\n\t\t\tpath = Config;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
w("/* End PBXGroup section */\n\n")

w("/* Begin PBXNativeTarget section */\n")
def target(key, name, cl, phases, deps, groups, pkgs, product, ptype):
    phase_lines = "".join(f"\t\t\t\t{I[p]} /* {n} */,\n" for p, n in phases)
    dep_lines = "".join(f"\t\t\t\t{I[d]} /* PBXTargetDependency */,\n" for d in deps)
    group_lines = "".join(f"\t\t\t\t{I[g]} /* {n} */,\n" for g, n in groups)
    pkg_lines = "".join(f"\t\t\t\t{I[p]} /* {n} */,\n" for p, n in pkgs)
    w(f"\t\t{I[key]} /* {name} */ = {{\n\t\t\tisa = PBXNativeTarget;\n\t\t\tbuildConfigurationList = {I[cl]} /* Build configuration list for PBXNativeTarget \"{name}\" */;\n"
      f"\t\t\tbuildPhases = (\n{phase_lines}\t\t\t);\n\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n{dep_lines}\t\t\t);\n"
      f"\t\t\tfileSystemSynchronizedGroups = (\n{group_lines}\t\t\t);\n\t\t\tname = {name};\n"
      f"\t\t\tpackageProductDependencies = (\n{pkg_lines}\t\t\t);\n\t\t\tproductName = {name};\n"
      f"\t\t\tproductReference = {I[product]} /* {name} */;\n\t\t\tproductType = \"{ptype}\";\n\t\t}};\n")
target("t_app", "DashProfit", "cl_app",
       [("app_sources", "Sources"), ("app_frameworks", "Frameworks"), ("app_resources", "Resources"), ("app_embed", "Embed Foundation Extensions")],
       ["dep_app_ext"], [("syncApp", "DashProfit"), ("syncShared", "Shared")], [("pkgDepApp", "DashProfitCore")] + [(dep, product) for pkg, dep, bf, product, url, version in REMOTE], "appProduct", "com.apple.product-type.application")
target("t_ext", "DashProfitBroadcast", "cl_ext",
       [("ext_sources", "Sources"), ("ext_frameworks", "Frameworks"), ("ext_resources", "Resources")],
       [], [("syncExt", "DashProfitBroadcast"), ("syncShared", "Shared")], [("pkgDepExt", "DashProfitCore")], "extProduct", "com.apple.product-type.app-extension")
target("t_tests", "DashProfitTests", "cl_tests",
       [("tests_sources", "Sources"), ("tests_frameworks", "Frameworks"), ("tests_resources", "Resources")],
       ["dep_tests_app"], [("syncTests", "DashProfitTests")], [], "testsProduct", "com.apple.product-type.bundle.unit-test")
w("/* End PBXNativeTarget section */\n\n")

w("/* Begin PBXProject section */\n")
w(f"\t\t{I['project']} /* Project object */ = {{\n\t\t\tisa = PBXProject;\n\t\t\tattributes = {{\n\t\t\t\tBuildIndependentTargetsInParallel = 1;\n"
  f"\t\t\t\tLastSwiftUpdateCheck = 1600;\n\t\t\t\tLastUpgradeCheck = 1600;\n\t\t\t\tTargetAttributes = {{\n"
  f"\t\t\t\t\t{I['t_app']} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;\n\t\t\t\t\t}};\n"
  f"\t\t\t\t\t{I['t_ext']} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;\n\t\t\t\t\t}};\n"
  f"\t\t\t\t\t{I['t_tests']} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;\n\t\t\t\t\t\tTestTargetID = {I['t_app']};\n\t\t\t\t\t}};\n"
  f"\t\t\t\t}};\n\t\t\t}};\n\t\t\tbuildConfigurationList = {I['cl_project']} /* Build configuration list for PBXProject \"DashProfit\" */;\n"
  f"\t\t\tdevelopmentRegion = en;\n\t\t\thasScannedForEncodings = 0;\n\t\t\tknownRegions = (\n\t\t\t\ten,\n\t\t\t\tBase,\n\t\t\t);\n"
  f"\t\t\tmainGroup = {I['mainGroup']};\n\t\t\tminimizedProjectReferenceProxies = 1;\n"
  f"\t\t\tpackageReferences = (\n\t\t\t\t{I['localPkg']} /* XCLocalSwiftPackageReference \"Packages/DashProfitCore\" */,\n"
  + "".join(f"\t\t\t\t{I[pkg]} /* XCRemoteSwiftPackageReference \"{repo_name(url)}\" */,\n" for pkg, dep, bf, product, url, version in REMOTE)
  + f"\t\t\t);\n"
  f"\t\t\tpreferredProjectObjectVersion = 77;\n\t\t\tproductRefGroup = {I['productsGroup']} /* Products */;\n\t\t\tprojectDirPath = \"\";\n\t\t\tprojectRoot = \"\";\n"
  f"\t\t\ttargets = (\n\t\t\t\t{I['t_app']} /* DashProfit */,\n\t\t\t\t{I['t_ext']} /* DashProfitBroadcast */,\n\t\t\t\t{I['t_tests']} /* DashProfitTests */,\n\t\t\t);\n\t\t}};\n")
w("/* End PBXProject section */\n\n")

w("/* Begin PBXResourcesBuildPhase section */\n")
for key in ["app_resources", "ext_resources", "tests_resources"]:
    w(f"\t\t{I[key]} /* Resources */ = {{\n\t\t\tisa = PBXResourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
w("/* End PBXResourcesBuildPhase section */\n\n")

w("/* Begin PBXSourcesBuildPhase section */\n")
for key in ["app_sources", "ext_sources", "tests_sources"]:
    w(f"\t\t{I[key]} /* Sources */ = {{\n\t\t\tisa = PBXSourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
w("/* End PBXSourcesBuildPhase section */\n\n")

w("/* Begin PBXTargetDependency section */\n")
for dep, target_key, proxy in [("dep_app_ext", "t_ext", "proxy_app_ext"), ("dep_tests_app", "t_app", "proxy_tests_app")]:
    name = "DashProfitBroadcast" if target_key == "t_ext" else "DashProfit"
    w(f"\t\t{I[dep]} /* PBXTargetDependency */ = {{\n\t\t\tisa = PBXTargetDependency;\n\t\t\ttarget = {I[target_key]} /* {name} */;\n\t\t\ttargetProxy = {I[proxy]} /* PBXContainerItemProxy */;\n\t\t}};\n")
w("/* End PBXTargetDependency section */\n\n")

w("/* Begin XCBuildConfiguration section */\n")
w(build_config("bc_project_debug", "Debug", project_debug, base="fr_signing"))
w(build_config("bc_project_release", "Release", project_release, base="fr_signing"))
w(build_config("bc_app_debug", "Debug", app_settings))
w(build_config("bc_app_release", "Release", app_settings))
w(build_config("bc_ext_debug", "Debug", ext_settings))
w(build_config("bc_ext_release", "Release", ext_settings))
w(build_config("bc_tests_debug", "Debug", tests_settings))
w(build_config("bc_tests_release", "Release", tests_settings))
w("/* End XCBuildConfiguration section */\n\n")

w("/* Begin XCConfigurationList section */\n")
for cl, label, d, r in [
    ("cl_project", 'PBXProject "DashProfit"', "bc_project_debug", "bc_project_release"),
    ("cl_app", 'PBXNativeTarget "DashProfit"', "bc_app_debug", "bc_app_release"),
    ("cl_ext", 'PBXNativeTarget "DashProfitBroadcast"', "bc_ext_debug", "bc_ext_release"),
    ("cl_tests", 'PBXNativeTarget "DashProfitTests"', "bc_tests_debug", "bc_tests_release"),
]:
    w(f"\t\t{I[cl]} /* Build configuration list for {label} */ = {{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n"
      f"\t\t\t\t{I[d]} /* Debug */,\n\t\t\t\t{I[r]} /* Release */,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n\t\t}};\n")
w("/* End XCConfigurationList section */\n\n")

w("/* Begin XCLocalSwiftPackageReference section */\n")
w(f"\t\t{I['localPkg']} /* XCLocalSwiftPackageReference \"Packages/DashProfitCore\" */ = {{\n\t\t\tisa = XCLocalSwiftPackageReference;\n\t\t\trelativePath = Packages/DashProfitCore;\n\t\t}};\n")
w("/* End XCLocalSwiftPackageReference section */\n\n")

w("/* Begin XCRemoteSwiftPackageReference section */\n")
for pkg, dep, bf, product, url, version in REMOTE:
    w(f"\t\t{I[pkg]} /* XCRemoteSwiftPackageReference \"{repo_name(url)}\" */ = {{\n\t\t\tisa = XCRemoteSwiftPackageReference;\n"
      f"\t\t\trepositoryURL = \"{url}\";\n\t\t\trequirement = {{\n\t\t\t\tkind = upToNextMajorVersion;\n\t\t\t\tminimumVersion = {version};\n\t\t\t}};\n\t\t}};\n")
w("/* End XCRemoteSwiftPackageReference section */\n\n")

w("/* Begin XCSwiftPackageProductDependency section */\n")
for key in ["pkgDepApp", "pkgDepExt"]:
    w(f"\t\t{I[key]} /* DashProfitCore */ = {{\n\t\t\tisa = XCSwiftPackageProductDependency;\n\t\t\tproductName = DashProfitCore;\n\t\t}};\n")
for pkg, dep, bf, product, url, version in REMOTE:
    w(f"\t\t{I[dep]} /* {product} */ = {{\n\t\t\tisa = XCSwiftPackageProductDependency;\n\t\t\tpackage = {I[pkg]} /* XCRemoteSwiftPackageReference \"{repo_name(url)}\" */;\n\t\t\tproductName = {product};\n\t\t}};\n")
w("/* End XCSwiftPackageProductDependency section */\n")

w(f"\t}};\n\trootObject = {I['project']} /* Project object */;\n}}\n")

proj_dir = os.path.join(root, "DashProfit.xcodeproj")
os.makedirs(os.path.join(proj_dir, "xcshareddata", "xcschemes"), exist_ok=True)
with open(os.path.join(proj_dir, "project.pbxproj"), "w") as f:
    f.write("".join(out))

def ref(key, name, product):
    return (f'            <BuildableReference\n               BuildableIdentifier = "primary"\n               BlueprintIdentifier = "{I[key]}"\n'
            f'               BuildableName = "{product}"\n               BlueprintName = "{name}"\n               ReferencedContainer = "container:DashProfit.xcodeproj">\n            </BuildableReference>\n')

scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES"
      buildArchitectures = "Automatic">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
{ref("t_app", "DashProfit", "DashProfit.app")}         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES"
      shouldAutocreateTestPlan = "YES">
      <Testables>
         <TestableReference
            skipped = "NO"
            parallelizable = "NO">
{ref("t_tests", "DashProfitTests", "DashProfitTests.xctest")}         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
{ref("t_app", "DashProfit", "DashProfit.app")}      </BuildableProductRunnable>
      <StoreKitConfigurationFileReference
         identifier = "../../DashProfitTests/DashProfit.storekit">
      </StoreKitConfigurationFileReference>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
{ref("t_app", "DashProfit", "DashProfit.app")}      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
'''
with open(os.path.join(proj_dir, "xcshareddata", "xcschemes", "DashProfit.xcscheme"), "w") as f:
    f.write(scheme)
print("ok")
