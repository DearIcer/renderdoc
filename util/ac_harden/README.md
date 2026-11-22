# 硬化构建（AC 生存版）使用说明

目标：让 `rdhelper`/GUI 这套工具在带内核反作弊（ACE / mhyprot）的客户端里**能正常工作、且不暴露自己是谁**。

## 1. 构建

全解决方案已统一到 **v143 工具集**（原来 53 个工程是 v145）。v143 的编译器与工具集文件
在 VS2022 里，所以要用 VS2022 的 MSBuild 构建，用 VS18 的 MSBuild 会找不到 14.3x：

```powershell
$msbuild = "C:\Program Files\Microsoft Visual Studio\2022\Community\MSBuild\Current\Bin\MSBuild.exe"
$repo    = "D:\Github-WebProject\renderdoc"
$sd      = "$repo\\"

# 普通构建，行为与以前完全一致
& $msbuild "$repo\renderdoc.sln" /p:Configuration=Release /p:Platform=x64

# 硬化 + 改名构建
& $msbuild "$repo\renderdoc\renderdoc.vcxproj" /p:Configuration=Release /p:Platform=x64 `
    /p:SolutionDir=$sd /p:RDOC_AC=1 /p:RD_BRAND=syshelper
& $msbuild "$repo\renderdoccmd\renderdoccmd.vcxproj" /p:Configuration=Release /p:Platform=x64 `
    /p:SolutionDir=$sd /p:RDOC_AC=1 /p:RD_BRAND=syshelper
& $msbuild "$repo\qrenderdoc\qrenderdoc_local.vcxproj" /p:Configuration=Release /p:Platform=x64 `
    /p:SolutionDir=$sd /p:RDOC_AC=1 /p:RD_BRAND=syshelper
```

工具集版本：默认取 VS2022 的 14.38（v143 GA）。想用更新的 v143 补丁版，加
`/p:VCToolsVersion=14.44.35207`（本机已装 14.38.33130 与 14.44.35207）。

产物：`x64\Release\syshelper.dll`、`syshelpercmd.exe`、`syshelper.exe`。

`RD_BRAND` 只影响三个出货工程（DLL / CLI / GUI）；`RD_TARGET_NAME` 没有默认值，
否则全局属性会把 `breakpad_common.lib`、`version.lib` 这类依赖库一起改名，链接直接崩。

注意：`renderdoc\3rdparty\breakpad\...` 的四个工程不会被 ProjectReference 自动拉起
（本仓库既有问题），第一次构建先单独编一遍：

```powershell
foreach($p in @('renderdoc\3rdparty\breakpad\client\windows\common.vcxproj',
                'renderdoc\3rdparty\breakpad\client\windows\crash_generation\crash_generation_client.vcxproj',
                'renderdoc\3rdparty\breakpad\client\windows\crash_generation\crash_generation_server.vcxproj',
                'renderdoc\3rdparty\breakpad\client\windows\handler\exception_handler.vcxproj')) {
  & $msbuild "$repo\$p" /p:Configuration=Release /p:Platform=x64 /p:SolutionDir=$sd
}
```

`util\test\demos\demos.vcxproj` 与 `renderdoc\driver\ihv\amd\AMD_RGP.vcxproj` 仍是 v140，
两者都不在 `renderdoc.sln` 里，不影响主构建。

## 2. 构建期做了什么（`RDOC_AC=1`）

| 开关 | 位置 | 效果 |
|---|---|---|
| `RDOC_AC_HARDENED` | `util/ac_harden/ac_harden.props` | 打开下面所有门控；无 PDB |
| `OUTPUT_LOG_TO_DISK/DEBUG_OUT = OFF` | `renderdoc/common/globalconfig.h` | 不写日志文件、不 `OutputDebugString` |
| `FORCE_ASSERTS = OFF`、`DEBUGBREAK_ON_ERROR_LOG = OFF` | 同上 | 受保护进程里不留 `int3` |
| `INCLUDE_LOCATION_IN_LOG = OFF` | 同上 | 日志行不带源路径（残留的字面量由 scrub 脚本清） |
| 无 TCP 监听 | `renderdoc/core/core.cpp` | 不开 38920–38927，捕获靠热键/文件触发 |
| 无崩溃处理器 | `renderdoc/core/core.cpp` | 不起子进程、不建命名 Event |
| 无 MinHook | `renderdoc/os/win32/win32_hook.cpp` | 零 `.text` 补丁，只做 IAT/vtable |
| 无 `CreateProcess*` 钩子 | `renderdoc/os/win32/sys_win32_hooks.cpp` | 不碰宿主的 IAT |
| 线程劫持注入 | `renderdoc/os/win32/win32_manualmap.cpp` | DllMain / TLS 回调 / 远端 shellcode 都跑在**已有线程**上，不触发线程创建通知 |
| 抹 PE 头 + 摘 LDR | `renderdoc/os/win32/win32_libentry.cpp` | 内存里找不到 `MZ`/节表 |
| `%TEMP%\<brand>` | `renderdoc/os/win32/win32_stringio.cpp` | 捕获/日志目录不再叫 RenderDoc |
| 品牌身份 | `qrenderdoc/Code/Brand.h`、`renderdoc/common/brand.h` | 窗口标题、`%APPDATA%`、QSettings、关于框全部跟 `RD_BRAND` |
| 断网 | `qrenderdoc/Code/Interface/Analytics.h`、`CrashDialog`、`UpdateDialog`、`PersistantConfig.h` | 遥测/上报/下载全部编不进去或直接 return |

## 3. 出包前后必跑的三步

```powershell
# 1) 覆盖残留字符串（等长填充，PE 布局不变）
powershell -File util\ac_harden\scrub_strings.ps1 -Path x64\Release\syshelper.dll

# 2) 门禁：还有没有泄漏
powershell -File util\ac_harden\scan_strings.ps1 -Path x64\Release

# 3) 全系统痕迹审计（AC 的 ring0 服务干的就是这件事）
powershell -File util\ac_harden\ac_scan.ps1 -Deep -Json trace.json
```

`postbuild.ps1` 把 1+2 串起来，可挂到 CI 或手跑：

```powershell
powershell -File util\ac_harden\postbuild.ps1 -StripRichHeader
```

实测（本仓库当前 `syshelper.dll`，24 MB）：

| 阶段 | 泄漏 token | ABI（允许） |
|---|---|---|
| 构建产物 | `renderdoc`×603、`RenderDoc`×82、`qrenderdoc`×2、`baldurk`/`Baldur`×66、github 链接×6、源路径×275 | `RENDERDOC`×204、Vulkan 层名×11 |
| scrub 之后 | **0（leak-free）** | 同上 |

校验：scrub 前后同一路径 `LoadLibraryW` 得到**同一基址**，`GRAPHHELPER_GetAPI` /
`INTERNAL_SetCaptureOptions` 解析到**同一地址**，`dumpbin /exports` 名称与 RVA 不变。

## 4. 为什么要留 `RENDERDOC_*` 导出名

`RENDERDOC_GetAPI` / `INTERNAL_*` 是 GUI、CLI 和宿主程序用 `GetProcAddress` 解析的 ABI，
擦掉就等于把回放和注入打断。它们以大写出现，字符串扫描器按大小写区分（小写 `renderdoc`
判失败，大写 `RENDERDOC` 仅提示），所以门禁不会误报。

## 5. 没有覆盖到的部分（上线前必须知道）

| 项 | 说明 |
|---|---|
| 模块签名 | ACE/mhyprot 在 ring0 做模块签名白名单。线程劫持 + 抹头能让内存里没有镜像特征，但"无签名模块"这件事本身无法在用户态消除 |
| wrapper 归属 | D3D11/D3D12 驱动是 wrapper 式（`WrappedID3D11Device`），游戏手里的 device vtable 在我们的模块里。PIX/Nsight 同理，这是"看得到 drawcall"的固有代价 |
| 联网局 | 服务端行为统计与客户端检测是两条线，客户端干净不代表服务端不记 |

这三项用 `ac_scan` + 实机 30 分钟冒烟来评估，不要凭感觉上线。
