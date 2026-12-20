#define UNICODE
#define _UNICODE
#include <windows.h>
#include <shellapi.h>
#include <winreg.h>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>
#include <set>
#include <system_error>
#include <sstream>
#include <algorithm>
#include <cwctype>
#include <cstdint>
namespace fs = std::filesystem;

static void alert(const std::wstring& s) { MessageBoxW(nullptr, s.c_str(), L"VLC Portable", MB_ICONERROR | MB_OK); }
static std::wstring envval(const wchar_t* n) {
    DWORD len = GetEnvironmentVariableW(n,nullptr,0); if(!len) return L"";
    std::wstring v(len,L'\0'); DWORD wrote=GetEnvironmentVariableW(n,v.data(),len);
    if(!wrote) return L""; v.resize(wrote); return v;
}
static bool pathExists(const fs::path& p) { std::error_code ec; return fs::exists(p,ec); }
static std::wstring quote(const std::wstring& arg) {
    // Quote arguments using Windows CreateProcess quoting rules.
    if (arg.find_first_of(L" \t\n\v\"")==std::wstring::npos && !arg.empty()) return arg;
    std::wstring out=L"\""; size_t backslashes=0;
    for(wchar_t c:arg) {
        if(c==L'\\') ++backslashes;
        else if(c==L'"') {out.append(backslashes*2+1,L'\\'); out+=L'"'; backslashes=0;}
        else {out.append(backslashes,L'\\'); backslashes=0; out+=c;}
    }
    out.append(backslashes*2,L'\\'); out+=L'"'; return out;
}
static void logline(const fs::path& log, const std::wstring& s) {
    std::wofstream f(log,std::ios::app); if(f) f << s << L'\n';
}
static std::set<std::wstring> inspectHost() {
    std::set<std::wstring> found;
    struct Target {std::wstring base; const wchar_t* label;};
    std::vector<Target> targets={
        {envval(L"APPDATA"),L"AppData"}, {envval(L"LOCALAPPDATA"),L"LocalAppData"},
        {envval(L"PROGRAMDATA"),L"ProgramData"}, {envval(L"TEMP"),L"Temp"}};
    for(auto& t:targets) {
        if(t.base.empty()) continue;
        fs::path parent=t.base;
        std::error_code ec;
        for(auto& de:fs::directory_iterator(parent,ec)) {
            if(ec) break;
            std::wstring name=de.path().filename().wstring();
            std::transform(name.begin(),name.end(),name.begin(),towlower);
            if(name==L"vlc" || name.rfind(L"vlc-",0)==0 || name.rfind(L"vlc.",0)==0 || name==L"videolan")
                found.insert(std::wstring(t.label)+L": "+de.path().wstring());
        }
    }
    auto checkreg=[&](HKEY key,const wchar_t* sub){
        HKEY h=nullptr; if(RegOpenKeyExW(key,sub,0,KEY_READ,&h)==ERROR_SUCCESS){
            found.insert(std::wstring(L"Registry HKCU: ")+sub); RegCloseKey(h);
        }
    };
    checkreg(HKEY_CURRENT_USER,L"Software\\VideoLAN");
    checkreg(HKEY_CURRENT_USER,L"Software\\Classes\\Applications\\vlc.exe");
    fs::path crashes=fs::path(envval(L"LOCALAPPDATA"))/L"CrashDumps";
    std::error_code ec;
    for(auto& de:fs::directory_iterator(crashes,ec)) {
        if(ec)break;
        std::wstring n=de.path().filename().wstring();
        std::transform(n.begin(),n.end(),n.begin(),towlower);
        if(n.rfind(L"vlc.exe",0)==0)found.insert(L"CrashDump: "+de.path().wstring());
    }
    return found;
}
static int runAndWait(const std::wstring& exe, std::wstring cmd, const fs::path& cwd, bool hide=false) {
    STARTUPINFOW si={}; si.cb=sizeof(si);
    PROCESS_INFORMATION pi={};
    if(hide) {si.dwFlags=STARTF_USESHOWWINDOW; si.wShowWindow=SW_HIDE;}
    DWORD flags=hide?CREATE_NO_WINDOW:0;
    std::vector<wchar_t> buffer(cmd.begin(),cmd.end());buffer.push_back(0);
    if(!CreateProcessW(exe.c_str(), buffer.data(), nullptr,nullptr,FALSE,flags,nullptr,cwd.c_str(),&si,&pi))return -1;
    WaitForSingleObject(pi.hProcess,INFINITE);
    DWORD ec=1; GetExitCodeProcess(pi.hProcess,&ec);
    CloseHandle(pi.hThread);CloseHandle(pi.hProcess);
    return (int)ec;
}
int WINAPI wWinMain(HINSTANCE,HINSTANCE,LPWSTR,int) {
    wchar_t own[MAX_PATH+1]={}; if(!GetModuleFileNameW(nullptr,own,MAX_PATH))return 5;
    fs::path root=fs::path(own).parent_path();
    // Prevent overlapping launchers from breaking a portable-profile junction or swap.
    uint64_t h=14695981039346656037ull;
    for(wchar_t c : root.wstring()) {h ^= (uint64_t)towlower(c);h *= 1099511628211ull;}
    std::wstring mutexName=L"Local\\VLCPortable-"+std::to_wstring(h);
    HANDLE mutex=CreateMutexW(nullptr,FALSE,mutexName.c_str());
    if(mutex && GetLastError()==ERROR_ALREADY_EXISTS) {
        CloseHandle(mutex);
        alert(L"This VLC Portable instance is already running. Open additional files from the VLC window.");
        return 10;
    }
    fs::path data=root/L"Data", profile=data/L"VLC", traces=data/L"TraceGuard";
    fs::path app=root/L"App"/L"VLC", exe=app/L"vlc.exe", link=app/L"portable";
    std::error_code ec;
    fs::create_directories(traces,ec);
    if(ec||!pathExists(exe)) {alert(L"The VLC application files are missing or Data is not writable.\nVerify that App\\VLC\\vlc.exe exists.");return 2;}
    auto log=traces/L"TraceGuard.log";
    logline(log,L"=== VLCPortable launch ===");
    logline(log,L"Root: "+root.wstring());
    auto before=inspectHost();
    auto marker=traces/L"owned-junction.marker", swapMarker=traces/L"owned-folder-swap.marker";
    bool fallback=false;
    DWORD a=GetFileAttributesW(link.c_str());
    if(a!=INVALID_FILE_ATTRIBUTES) {
        if(a&FILE_ATTRIBUTE_REPARSE_POINT) {
            if(!pathExists(marker)) {alert(L"App\\VLC\\portable contains an unrecognized link.\nTo protect your existing data, this launcher will not replace it.");return 3;}
            if(!RemoveDirectoryW(link.c_str())) {alert(L"Unable to refresh portable folder junction. Close other VLC instances.");return 4;}
        } else if((a&FILE_ATTRIBUTE_DIRECTORY) && pathExists(swapMarker)) {
            fallback=true; logline(log,L"Recovered portable folder from an interrupted previous launch.");
        } else {
            alert(L"App\\VLC\\portable already contains a regular directory.\nThe launcher will not overwrite it. Move its settings into Data\\VLC manually.");return 5;
        }
    }
    if(!fallback) {
        fs::create_directories(profile,ec);
        if(ec) {alert(L"Cannot create Data\\VLC.");return 6;}
        // VLC natively recognizes 'portable' beside vlc.exe; link it to Data/VLC.
        std::wstring cmd=L"cmd.exe /d /v:off /c mklink /J \""+link.wstring()+L"\" \""+profile.wstring()+L"\"";
        int ok=runAndWait(envval(L"ComSpec").empty()?L"C:\\Windows\\System32\\cmd.exe":envval(L"ComSpec"),cmd,root,true);
        if(ok==0 && pathExists(link)) {
            std::wofstream f(marker);f<<L"Created by VLC Portable launcher\n";
            logline(log,L"Storage: NTFS directory junction -> Data\\VLC");
        } else {
            // A FAT/exFAT-compatible folder swap: data is returned to Data after VLC exits.
            if(pathExists(link)) {alert(L"Portable junction could not be created safely.");return 7;}
            fs::rename(profile,link,ec);
            if(ec) {alert(L"Unable to activate VLC portable storage.\nCheck write access to App and Data.");return 8;}
            std::wofstream f(swapMarker); f<<L"Created by VLC Portable launcher\n";
            fallback=true;
            logline(log,L"Storage: folder-swap fallback (for non-NTFS drives)");
        }
    }
    // libdvdcss otherwise caches DVD title keys under Windows AppData.
    fs::create_directories(data/L"DVDcss",ec);
    if(!ec) SetEnvironmentVariableW(L"DVDCSS_CACHE",(data/L"DVDcss").c_str());
    // Forward paths/options exactly as supplied to launcher; no registry or file association edits.
    int argc=0;LPWSTR* args=CommandLineToArgvW(GetCommandLineW(),&argc);
    std::wstring vlcCmd=quote(exe.wstring());
    for(int i=1;args && i<argc;i++)vlcCmd+=L" "+quote(args[i]);
    if(args)LocalFree(args);
    int result=runAndWait(exe.wstring(),vlcCmd,app);
    logline(log,L"VLC exited with code="+std::to_wstring(result));
    if(fallback) {
        // If the process is interrupted, the folder is recovered on the next launch.
        if(!pathExists(profile)) {
            fs::rename(link,profile,ec);
            if(ec)logline(log,L"WARNING: unable to return portable profile to Data; App\\VLC\\portable contains it. Do NOT replace App yet.");
            else logline(log,L"Portable profile returned to Data\\VLC");
        } else logline(log,L"WARNING: Data\\VLC unexpectedly exists; portable profile left in App for safety.");
    }
    // A recursive installer upgrade must not encounter a live link to the profile.
    // Only remove the junction itself, after checking the marker and its target.
    if(!fallback && pathExists(marker)) {
        const DWORD attr = GetFileAttributesW(link.c_str());
        if(attr != INVALID_FILE_ATTRIBUTES && (attr & FILE_ATTRIBUTE_REPARSE_POINT)
           && fs::equivalent(link,profile,ec) && RemoveDirectoryW(link.c_str())) {
            fs::remove(marker,ec);
        } else {
            logline(log,L"WARNING: check App\\VLC\\portable before upgrading.");
        }
    }
    auto after=inspectHost();
    for(auto& p:after) if(!before.count(p)) {
        logline(log,L"NEW HOST TRACE: "+p);
        // Clean only empty, newly-created app-specific directories, never files,
        // shared caches, registry keys or any pre-existing directory.
        size_t sep=p.find(L": ");
        if(sep!=std::wstring::npos && p.rfind(L"Registry ",0)!=0 && p.rfind(L"CrashDump",0)!=0) {
            fs::path candidate=p.substr(sep+2);
            std::wstring base=candidate.filename().wstring();
            std::transform(base.begin(),base.end(),base.begin(),towlower);
            if(base==L"vlc" || base==L"videolan") {
                if(RemoveDirectoryW(candidate.c_str()))logline(log,L"Removed newly-created EMPTY app directory: "+candidate.wstring());
            }
        }
    }
    logline(log,L"TraceGuard finished. Pre-existing host data was not modified or removed.");
    return result<0?9:result;
}
