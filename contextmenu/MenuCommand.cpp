// Windows 11 desktop context menu command: "New wallpaper".
// Registered through a sparse package (AppxManifest.xml) so it appears in the modern menu.
#include <windows.h>
#include <shobjidl_core.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <wrl/module.h>
#include <wrl/implements.h>
#include <wrl/client.h>
#include <string>

using namespace Microsoft::WRL;

static HMODULE g_module = nullptr;

static std::wstring ModuleDirectory()
{
    wchar_t path[MAX_PATH]{};
    GetModuleFileNameW(g_module, path, MAX_PATH);
    PathRemoveFileSpecW(path);
    return path;
}

static bool IsDesktopFolder(IShellItemArray* items)
{
    if (!items) return true; // background invocation without an item: assume desktop
    ComPtr<IShellItem> item;
    if (FAILED(items->GetItemAt(0, &item))) return true;
    PWSTR itemPath = nullptr;
    if (FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &itemPath))) return false;
    bool match = false;
    for (REFKNOWNFOLDERID id : { FOLDERID_Desktop, FOLDERID_PublicDesktop })
    {
        PWSTR desktop = nullptr;
        if (SUCCEEDED(SHGetKnownFolderPath(id, 0, nullptr, &desktop)))
        {
            if (_wcsicmp(desktop, itemPath) == 0) match = true;
            CoTaskMemFree(desktop);
        }
    }
    CoTaskMemFree(itemPath);
    return match;
}

class __declspec(uuid("924AA28D-3415-4303-B15B-9EFF2F639DF1")) NewWallpaperCommand final
    : public RuntimeClass<RuntimeClassFlags<ClassicCom>, IExplorerCommand, IObjectWithSite>
{
public:
    IFACEMETHODIMP GetTitle(IShellItemArray*, LPWSTR* name) override { return SHStrDupW(L"New wallpaper", name); }
    IFACEMETHODIMP GetIcon(IShellItemArray*, LPWSTR* icon) override
    {
        return SHStrDupW((ModuleDirectory() + L"\\MotivationWallpaper.ico").c_str(), icon);
    }
    IFACEMETHODIMP GetToolTip(IShellItemArray*, LPWSTR* tip) override { *tip = nullptr; return E_NOTIMPL; }
    IFACEMETHODIMP GetCanonicalName(GUID* guid) override { *guid = __uuidof(NewWallpaperCommand); return S_OK; }
    IFACEMETHODIMP GetState(IShellItemArray* items, BOOL, EXPCMDSTATE* state) override
    {
        *state = IsDesktopFolder(items) ? ECS_ENABLED : ECS_HIDDEN;
        return S_OK;
    }
    IFACEMETHODIMP Invoke(IShellItemArray*, IBindCtx*) override
    {
        std::wstring exe = ModuleDirectory() + L"\\NewWallpaper.exe";
        std::wstring cmd = L"\"" + exe + L"\"";
        STARTUPINFOW si{ sizeof(si) };
        PROCESS_INFORMATION pi{};
        if (!CreateProcessW(exe.c_str(), cmd.data(), nullptr, nullptr, FALSE, 0, nullptr, nullptr, &si, &pi))
            return HRESULT_FROM_WIN32(GetLastError());
        CloseHandle(pi.hThread);
        CloseHandle(pi.hProcess);
        return S_OK;
    }
    IFACEMETHODIMP GetFlags(EXPCMDFLAGS* flags) override { *flags = ECF_DEFAULT; return S_OK; }
    IFACEMETHODIMP EnumSubCommands(IEnumExplorerCommand** e) override { *e = nullptr; return E_NOTIMPL; }

    IFACEMETHODIMP SetSite(IUnknown* site) override { m_site = site; return S_OK; }
    IFACEMETHODIMP GetSite(REFIID riid, void** site) override { return m_site.CopyTo(riid, site); }

private:
    ComPtr<IUnknown> m_site;
};

CoCreatableClass(NewWallpaperCommand)

STDAPI DllGetClassObject(REFCLSID clsid, REFIID riid, void** instance)
{
    return Module<InProc>::GetModule().GetClassObject(clsid, riid, instance);
}

STDAPI DllCanUnloadNow()
{
    return Module<InProc>::GetModule().Terminate() ? S_OK : S_FALSE;
}

BOOL APIENTRY DllMain(HMODULE module, DWORD reason, LPVOID)
{
    if (reason == DLL_PROCESS_ATTACH)
    {
        g_module = module;
        DisableThreadLibraryCalls(module);
    }
    return TRUE;
}
