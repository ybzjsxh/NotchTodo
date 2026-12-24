#!/usr/bin/env python3
from pathlib import Path
import hashlib
root = Path(__file__).resolve().parent.parent
# Identifiers come from Config/Project.xcconfig and the generated, uncommitted
# Config/Local.xcconfig so no bundle ID or team ends up in this file.
TEAM_SETTING = ' DEVELOPMENT_TEAM = "$(NOTCHTODO_TEAM_ID)";'
objects = []
def uid(s): return hashlib.sha1(s.encode()).hexdigest()[:24].upper()
def obj(key, content):
    objects.append(f'{uid(key)} = {{ {content} }};')
    return uid(key)
def refs(xs): return '(' + ','.join(xs) + ',)'
sources = sorted(p.relative_to(root) for p in (root/'NotchTodo').rglob('*.swift'))
files = {p.name: obj(str(p), f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = "{p}"; sourceTree = "<group>";') for p in sources}
widget_sources = ['AccentTheme.swift', 'AppLanguage.swift', 'TodoLiveActivity.swift',
                  'TodoLiveActivityIntent.swift', 'TodoLiveActivityWidget.swift']
ios_sources = ['TodoLiveActivity.swift', 'TodoLiveActivityController.swift', 'TodoLiveActivityIntent.swift']
mac_sources = ['MacAppInstance.swift']
renderer = obj('renderer', 'isa = PBXFileReference; lastKnownFileType = folder; path = NotchTodo/Resources/Renderer; sourceTree = "<group>";')
app_icon = obj('app-icon', 'isa = PBXFileReference; lastKnownFileType = folder.iconcomposer.icon; path = NotchTodo/Resources/AppIcon.icon; sourceTree = "<group>";')
# Alternate icons stay in the project navigator on both platforms; only iOS compiles them as alternate app icons.
# Checkmark is the primary AppIcon on every device; Checkbox, Medallion and Classic keep their
# existing alternate identifiers so stored selections keep resolving.
alternate_icon_refs = {name: obj(f'app-icon-{name}', f'isa = PBXFileReference; lastKnownFileType = folder.iconcomposer.icon; path = NotchTodo/Resources/AppIcon-{name}.icon; sourceTree = "<group>";') for name in ['E', 'C', 'Classic']}
app_icon_choices = obj('app-icon-choices', 'isa = PBXFileReference; lastKnownFileType = folder; path = NotchTodo/Resources/AppIconChoices; sourceTree = "<group>";')
mac_assets = obj('mac-assets', 'isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = NotchTodo/Resources/MacAssets.xcassets; sourceTree = "<group>";')
pop_sound = obj('pop-sound', 'isa = PBXFileReference; lastKnownFileType = audio.mp3; path = NotchTodo/Resources/pop.mp3; sourceTree = "<group>";')
localizations = sorted((root/'NotchTodo/Resources').glob('*.lproj/Localizable.strings'))
regions = [p.parent.stem for p in localizations]
localized_files = [obj(f'localization-{region}', f'isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = "{region}"; path = "{path.relative_to(root)}"; sourceTree = "<group>";')
                   for region, path in zip(regions, localizations)]
strings = obj('localizable-strings', f'isa = PBXVariantGroup; children = {refs(localized_files)}; name = Localizable.strings; sourceTree = "<group>";')
version_config = obj('version-config', 'isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = Config/Version.xcconfig; sourceTree = "<group>";')
project_config = obj('project-config', 'isa = PBXFileReference; lastKnownFileType = text.xcconfig; path = Config/Project.xcconfig; sourceTree = "<group>";')
plists = [obj(name, f'isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Config/{name}; sourceTree = "<group>";')
          for name in ['macOS-Info.plist', 'iOS-Info.plist', 'LiveActivity-Info.plist', 'NotchTodo.entitlements']]
info_translations = [obj(f'info-localization-{region}', f'isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = "{region}"; path = "NotchTodo/Resources/{region}.lproj/InfoPlist.strings"; sourceTree = "<group>";') for region in regions]
info_strings = obj('info-strings', f'isa = PBXVariantGroup; children = {refs(info_translations)}; name = InfoPlist.strings; sourceTree = "<group>";')
markdown_package = obj('markdown-package', 'isa = XCRemoteSwiftPackageReference; repositoryURL = "https://github.com/LiYanan2004/MarkdownView.git"; requirement = { kind = revision; revision = bc8f5fbcb068426b7029da51522ff0124b66ac89; };')
ios_platform_settings = ' IPHONEOS_DEPLOYMENT_TARGET = 17.0; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator"; TARGETED_DEVICE_FAMILY = "1,2";'

widget = 'NotchTodoLiveActivity'
widget_product = obj(widget+'product', f'isa = PBXFileReference; explicitFileType = wrapper.app-extension; path = "{widget}.appex"; sourceTree = BUILT_PRODUCTS_DIR;')
widget_builds = [obj(widget+files[name], f'isa = PBXBuildFile; fileRef = {files[name]};') for name in widget_sources]
widget_strings = obj(widget+'localizations', f'isa = PBXBuildFile; fileRef = {strings};')
widget_sp = obj(widget+'sources', f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = {refs(widget_builds)}; runOnlyForDeploymentPostprocessing = 0;')
widget_rp = obj(widget+'resources', f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({widget_strings},); runOnlyForDeploymentPostprocessing = 0;')
widget_configs = []
for mode in ['Debug', 'Release']:
    optimization = '-Onone' if mode == 'Debug' else '-O'
    settings = (f'PRODUCT_NAME = "{widget}"; PRODUCT_BUNDLE_IDENTIFIER = "$(NOTCHTODO_LIVE_ACTIVITY_BUNDLE_ID)"; '
                f'SDKROOT = iphoneos; GENERATE_INFOPLIST_FILE = YES; INFOPLIST_FILE = "Config/LiveActivity-Info.plist"; '
                f'SWIFT_VERSION = 5.0; SWIFT_OPTIMIZATION_LEVEL = "{optimization}"; CODE_SIGN_STYLE = Automatic;{TEAM_SETTING} '
                'APPLICATION_EXTENSION_API_ONLY = YES; SKIP_INSTALL = YES; '
                'LD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"); '
                'SWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited) NOTCHTODO_LIVE_ACTIVITY_EXTENSION";'
                + ios_platform_settings)
    widget_configs.append(obj(widget+mode, f'isa = XCBuildConfiguration; name = {mode}; baseConfigurationReference = {project_config}; buildSettings = {{ {settings} }};'))
widget_cl = obj(widget+'config', f'isa = XCConfigurationList; buildConfigurations = {refs(widget_configs)}; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
widget_target = obj(widget+'target', f'isa = PBXNativeTarget; name = "{widget}"; productName = "{widget}"; productReference = {widget_product}; productType = "com.apple.product-type.app-extension"; buildConfigurationList = {widget_cl}; buildPhases = ({widget_sp},{widget_rp},); buildRules = (); dependencies = ();')
widget_dependency = obj('ios-live-activity-dependency', f'isa = PBXTargetDependency; target = {widget_target};')
widget_embed = obj('ios-live-activity-embed', f'isa = PBXBuildFile; fileRef = {widget_product}; settings = {{ ATTRIBUTES = (RemoveHeadersOnCopy,); }};')
widget_embed_phase = obj('ios-embed-extensions', f'isa = PBXCopyFilesBuildPhase; name = "Embed App Extensions"; buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 13; files = ({widget_embed},); runOnlyForDeploymentPostprocessing = 0;')

products=[]; targets=[]
for name, platform in [('NotchTodo','macosx'),('NotchTodo-iOS','iphoneos')]:
    product=obj(name+'product', f'isa = PBXFileReference; explicitFileType = wrapper.application; path = "{name}.app"; sourceTree = BUILT_PRODUCTS_DIR;')
    products.append(product)
    builds=[obj(name+f, f'isa = PBXBuildFile; fileRef = {f};') for filename, f in files.items()
            if filename != 'TodoLiveActivityWidget.swift'
            and (platform == 'iphoneos' or filename not in ios_sources)
            and (platform == 'macosx' or filename not in mac_sources)]
    resources = [obj(name+'resbuild',f'isa = PBXBuildFile; fileRef = {renderer};'),
                 obj(name+'pop-sound',f'isa = PBXBuildFile; fileRef = {pop_sound};'),
                 obj(name+'app-icon',f'isa = PBXBuildFile; fileRef = {app_icon};'),
                 obj(name+'app-icon-choices',f'isa = PBXBuildFile; fileRef = {app_icon_choices};'),
                 obj(name+'info-strings',f'isa = PBXBuildFile; fileRef = {info_strings};'),
                 obj(name+'localizations',f'isa = PBXBuildFile; fileRef = {strings};')]
    if platform == 'iphoneos':
        resources.extend(obj(f'{name}-app-icon-{icon_name}', f'isa = PBXBuildFile; fileRef = {icon_ref};') for icon_name, icon_ref in alternate_icon_refs.items())
    if platform == 'macosx':
        resources.append(obj(name+'mac-assets',f'isa = PBXBuildFile; fileRef = {mac_assets};'))
    sp=obj(name+'sources',f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = {refs(builds)}; runOnlyForDeploymentPostprocessing = 0;')
    rp=obj(name+'resources',f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = {refs(resources)}; runOnlyForDeploymentPostprocessing = 0;')
    markdown_product = obj(name+'markdown-product', f'isa = XCSwiftPackageProductDependency; package = {markdown_package}; productName = MarkdownView;')
    markdown_build = obj(name+'markdown-build', f'isa = PBXBuildFile; productRef = {markdown_product};')
    fp=obj(name+'frameworks',f'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ({markdown_build},); runOnlyForDeploymentPostprocessing = 0;')
    configs=[]
    for mode in ['Debug','Release']:
        settings=f'PRODUCT_NAME = "{name}"; PRODUCT_BUNDLE_IDENTIFIER = "$(NOTCHTODO_BUNDLE_ID)"; SDKROOT = {platform}; GENERATE_INFOPLIST_FILE = YES; SWIFT_VERSION = 5.0; CODE_SIGN_STYLE = Automatic;{TEAM_SETTING} ENABLE_HARDENED_RUNTIME = YES; SWIFT_OPTIMIZATION_LEVEL = "'+('-Onone' if mode=='Debug' else '-O')+'";'
        settings += ' CODE_SIGN_ENTITLEMENTS = "$(NOTCHTODO_CLOUD_ENTITLEMENTS)";'
        settings += ' ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;'
        if mode == 'Debug': settings += ' ONLY_ACTIVE_ARCH = YES;'
        if platform=='macosx': settings+=' MACOSX_DEPLOYMENT_TARGET = 14.0; SUPPORTED_PLATFORMS = macosx; INFOPLIST_FILE = "Config/macOS-Info.plist"; INFOPLIST_KEY_LSUIElement = YES;'
        else: settings+=ios_platform_settings+' INFOPLIST_FILE = "Config/iOS-Info.plist"; INFOPLIST_KEY_CFBundleDisplayName = "NotchTodo"; INFOPLIST_KEY_UILaunchScreen_Generation = YES; INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES; INFOPLIST_KEY_UISupportedInterfaceOrientations = "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"; ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "AppIcon-E AppIcon-C AppIcon-Classic";'
        configs.append(obj(name+mode, f'isa = XCBuildConfiguration; name = {mode}; baseConfigurationReference = {project_config}; buildSettings = {{ {settings} }};'))
    cl=obj(name+'config',f'isa = XCConfigurationList; buildConfigurations = {refs(configs)}; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
    phases = [sp, fp, rp]
    dependencies = '()'
    if platform == 'iphoneos':
        phases.append(widget_embed_phase)
        dependencies = refs([widget_dependency])
    targets.append(obj(name+'target',f'isa = PBXNativeTarget; name = "{name}"; productName = "{name}"; productReference = {product}; productType = "com.apple.product-type.application"; buildConfigurationList = {cl}; buildPhases = {refs(phases)}; buildRules = (); dependencies = {dependencies}; packageProductDependencies = ({markdown_product},);'))
products.append(widget_product)
targets.append(widget_target)
pg=obj('products',f'isa = PBXGroup; name = Products; children = {refs(products)}; sourceTree = "<group>";')
mg=obj('main',f'isa = PBXGroup; children = {refs(list(files.values())+[renderer,app_icon,app_icon_choices,*alternate_icon_refs.values(),mac_assets,pop_sound,strings,info_strings,version_config,project_config,*plists,pg])}; sourceTree = "<group>";')
pcs=[obj('project'+m,f'isa = XCBuildConfiguration; name = {m}; buildSettings = {{ CLANG_ENABLE_MODULES = YES; NOTCHTODO_CLOUD_ENTITLEMENTS = ""; }};') for m in ['Debug','Release']]
pc=obj('projectconfigs',f'isa = XCConfigurationList; buildConfigurations = {refs(pcs)}; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
known_regions = refs([f'"{region}"' for region in regions] + ['Base'])
project=obj('project',f'isa = PBXProject; attributes = {{ LastUpgradeCheck = 2630; }}; buildConfigurationList = {pc}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; knownRegions = {known_regions}; mainGroup = {mg}; productRefGroup = {pg}; projectDirPath = ""; projectRoot = ""; targets = {refs(targets)}; packageReferences = ({markdown_package},);')
p=root/'NotchTodo.xcodeproj'; p.mkdir(exist_ok=True)
(p/'project.pbxproj').write_text('// !$*UTF8*$!\n{ archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n'+'\n'.join(objects)+f'\n}}; rootObject = {project}; }}\n')
s=p/'xcshareddata/xcschemes';s.mkdir(parents=True,exist_ok=True)
for name in ['NotchTodo','NotchTodo-iOS']:
    if (s/(name+'.xcscheme')).exists():
        continue
    buildref=f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{uid(name+"target")}" BuildableName="{name}.app" BlueprintName="{name}" ReferencedContainer="container:NotchTodo.xcodeproj"/>'
    (s/(name+'.xcscheme')).write_text(f'''<?xml version="1.0" encoding="UTF-8"?><Scheme LastUpgradeVersion="2630" version="1.3"><BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{buildref}</BuildActionEntry></BuildActionEntries></BuildAction><LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{buildref}</BuildableProductRunnable></LaunchAction><ProfileAction buildConfiguration="Release"/><AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/></Scheme>''')
print('Generated NotchTodo.xcodeproj')
