#!/usr/bin/env python3
"""Generate XMPro.xcodeproj automatically from Sources/**/*.swift."""
import hashlib
import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJ_DIR = ROOT / "XMPro.xcodeproj"
SCHEME_DIR = PROJ_DIR / "xcshareddata" / "xcschemes"
PROJ_DIR.mkdir(parents=True, exist_ok=True)
SCHEME_DIR.mkdir(parents=True, exist_ok=True)

MARKETING_VERSION = os.environ.get("XMPRO_VERSION", "0.1.24")
BUILD_NUMBER = os.environ.get("XMPRO_BUILD", "32")


def uid(seed: str) -> str:
    return hashlib.sha1(seed.encode("utf-8")).hexdigest()[:24].upper()


swift_files = sorted(
    str(p.relative_to(ROOT))
    for p in (ROOT / "Sources").rglob("*.swift")
)

PROJECT_ID = uid("project:XMPro")
MAIN_GROUP_ID = uid("group:main")
SOURCES_GROUP_ID = uid("group:Sources")
RESOURCES_GROUP_ID = uid("group:Resources")
PRODUCTS_GROUP_ID = uid("group:Products")

APP_PRODUCT_ID = uid("product:XMPro.app")
APP_TARGET_ID = uid("target:XMPro")

SOURCES_PHASE_ID = uid("phase:sources")
FRAMEWORKS_PHASE_ID = uid("phase:frameworks")
RESOURCES_PHASE_ID = uid("phase:resources")

PROJ_CONFIG_LIST_ID = uid("configlist:project")
PROJ_DEBUG_ID = uid("config:project:debug")
PROJ_RELEASE_ID = uid("config:project:release")

TARGET_CONFIG_LIST_ID = uid("configlist:target")
TARGET_DEBUG_ID = uid("config:target:debug")
TARGET_RELEASE_ID = uid("config:target:release")

ASSETS_FILE_ID = uid("file:Resources/Assets.xcassets")
ASSETS_BUILD_ID = uid("build:Resources/Assets.xcassets")
INFO_PLIST_ID = uid("file:Resources/Info.plist")

file_refs = []
build_files = []
source_build_ids = []
source_file_ids = []

for rel in swift_files:
    fid = uid(f"file:{rel}")
    bid = uid(f"build:{rel}")
    name = os.path.basename(rel)
    file_refs.append(
        f'\t\t{fid} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; name = "{name}"; path = "{rel}"; sourceTree = "<group>"; }};'
    )
    build_files.append(
        f'\t\t{bid} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {fid} /* {name} */; }};'
    )
    source_build_ids.append(f'\t\t\t\t{bid} /* {name} in Sources */,')
    source_file_ids.append(f'\t\t\t\t{fid} /* {name} */,')

file_refs.append(
    f'\t\t{ASSETS_FILE_ID} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; name = Assets.xcassets; path = Resources/Assets.xcassets; sourceTree = "<group>"; }};'
)
file_refs.append(
    f'\t\t{INFO_PLIST_ID} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; name = Info.plist; path = Resources/Info.plist; sourceTree = "<group>"; }};'
)
file_refs.append(
    f'\t\t{APP_PRODUCT_ID} /* XMPro.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = XMPro.app; sourceTree = BUILT_PRODUCTS_DIR; }};'
)
build_files.append(
    f'\t\t{ASSETS_BUILD_ID} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {ASSETS_FILE_ID} /* Assets.xcassets */; }};'
)

pbxproj = f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 56;
	objects = {{

/* Begin PBXBuildFile section */
{chr(10).join(build_files)}
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
{chr(10).join(file_refs)}
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		{FRAMEWORKS_PHASE_ID} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		{MAIN_GROUP_ID} = {{
			isa = PBXGroup;
			children = (
				{SOURCES_GROUP_ID} /* Sources */,
				{RESOURCES_GROUP_ID} /* Resources */,
				{PRODUCTS_GROUP_ID} /* Products */,
			);
			sourceTree = "<group>";
		}};
		{SOURCES_GROUP_ID} /* Sources */ = {{
			isa = PBXGroup;
			children = (
{chr(10).join(source_file_ids)}
			);
			name = Sources;
			sourceTree = "<group>";
		}};
		{RESOURCES_GROUP_ID} /* Resources */ = {{
			isa = PBXGroup;
			children = (
				{ASSETS_FILE_ID} /* Assets.xcassets */,
				{INFO_PLIST_ID} /* Info.plist */,
			);
			name = Resources;
			sourceTree = "<group>";
		}};
		{PRODUCTS_GROUP_ID} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{APP_PRODUCT_ID} /* XMPro.app */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{APP_TARGET_ID} /* XMPro */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {TARGET_CONFIG_LIST_ID} /* Build configuration list for PBXNativeTarget "XMPro" */;
			buildPhases = (
				{SOURCES_PHASE_ID} /* Sources */,
				{FRAMEWORKS_PHASE_ID} /* Frameworks */,
				{RESOURCES_PHASE_ID} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = XMPro;
			productName = XMPro;
			productReference = {APP_PRODUCT_ID} /* XMPro.app */;
			productType = "com.apple.product-type.application";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{PROJECT_ID} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
			}};
			buildConfigurationList = {PROJ_CONFIG_LIST_ID} /* Build configuration list for PBXProject "XMPro" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = zh_CN;
			hasScannedForEncodings = 0;
			knownRegions = (
				zh_CN,
				en,
				Base,
			);
			mainGroup = {MAIN_GROUP_ID};
			productRefGroup = {PRODUCTS_GROUP_ID} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{APP_TARGET_ID} /* XMPro */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{RESOURCES_PHASE_ID} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{ASSETS_BUILD_ID} /* Assets.xcassets in Resources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		{SOURCES_PHASE_ID} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
{chr(10).join(source_build_ids)}
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
		{PROJ_DEBUG_ID} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = iphoneos;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
				SWIFT_VERSION = 5.0;
			}};
			name = Debug;
		}};
		{PROJ_RELEASE_ID} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				ENABLE_NS_ASSERTIONS = NO;
				ENABLE_STRICT_OBJC_MSGSEND = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				SDKROOT = iphoneos;
				SWIFT_COMPILATION_MODE = wholemodule;
				SWIFT_OPTIMIZATION_LEVEL = "-O";
				SWIFT_VERSION = 5.0;
				VALIDATE_PRODUCT = YES;
			}};
			name = Release;
		}};
		{TARGET_DEBUG_ID} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_STYLE = Manual;
				CURRENT_PROJECT_VERSION = {BUILD_NUMBER};
				DEVELOPMENT_TEAM = "";
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = Resources/Info.plist;
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = {MARKETING_VERSION};
				PRODUCT_BUNDLE_IDENTIFIER = com.teikengstudio.xmpro;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Debug;
		}};
		{TARGET_RELEASE_ID} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				CODE_SIGN_STYLE = Manual;
				CURRENT_PROJECT_VERSION = {BUILD_NUMBER};
				DEVELOPMENT_TEAM = "";
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = Resources/Info.plist;
				IPHONEOS_DEPLOYMENT_TARGET = 16.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = {MARKETING_VERSION};
				PRODUCT_BUNDLE_IDENTIFIER = com.teikengstudio.xmpro;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Release;
		}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{PROJ_CONFIG_LIST_ID} /* Build configuration list for PBXProject "XMPro" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{PROJ_DEBUG_ID} /* Debug */,
				{PROJ_RELEASE_ID} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{TARGET_CONFIG_LIST_ID} /* Build configuration list for PBXNativeTarget "XMPro" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{TARGET_DEBUG_ID} /* Debug */,
				{TARGET_RELEASE_ID} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */
	}};
	rootObject = {PROJECT_ID} /* Project object */;
}}
"""

(PROJ_DIR / "project.pbxproj").write_text(pbxproj, encoding="utf-8")

xcscheme = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{APP_TARGET_ID}"
               BuildableName = "XMPro.app"
               BlueprintName = "XMPro"
               ReferencedContainer = "container:XMPro.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <LaunchAction
      buildConfiguration = "Release"
      selectedDebuggerIdentifier = ""
      selectedLauncherIdentifier = "Xcode.IDEFoundation.Launcher.PosixSpawn"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{APP_TARGET_ID}"
            BuildableName = "XMPro.app"
            BlueprintName = "XMPro"
            ReferencedContainer = "container:XMPro.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""

(SCHEME_DIR / "XMPro.xcscheme").write_text(xcscheme, encoding="utf-8")
print(f"Generated XMPro.xcodeproj ({MARKETING_VERSION} b{BUILD_NUMBER}) with {len(swift_files)} Swift source files.")
