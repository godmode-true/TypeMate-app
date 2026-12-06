#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <shobjidl.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <strsafe.h>

#pragma comment(lib, "ole32.lib")
#pragma comment(lib, "oleaut32.lib")
#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "shlwapi.lib")
#pragma comment(lib, "uuid.lib")

/* {B8E4A1C2-7D3F-4A9E-B1C5-8F2E6D4A9B07} */
static const GUID CLSID_TypeMateTranscribeCommand =
{ 0xb8e4a1c2, 0x7d3f, 0x4a9e, { 0xb1, 0xc5, 0x8f, 0x2e, 0x6d, 0x4a, 0x9b, 0x07 } };

static HINSTANCE g_hInst = NULL;
static LONG g_moduleLocks = 0;
static INIT_ONCE g_iconRefInit = INIT_ONCE_STATIC_INIT;
static WCHAR g_iconRef[MAX_PATH + 8];

static const GUID CLSID_TypeMateMenu =
    { 0x4e31ea23, 0x7c83, 0x4636, { 0xb8, 0x9d, 0x7c, 0x2e, 0x15, 0x6e, 0x7b, 0xa1 } };
static const GUID CLSID_TypeMateCreateTextCommand =
    { 0x52aac476, 0x6615, 0x4924, { 0xa7, 0xc1, 0x64, 0xaa, 0x58, 0x69, 0x5e, 0x72 } };
static const GUID CLSID_TypeMateCreateInterviewTextCommand =
    { 0x56c1c112, 0xad0a, 0x4865, { 0xbf, 0xd3, 0xfc, 0xf6, 0xa3, 0xa0, 0x06, 0xa0 } };
static const GUID CLSID_TypeMateTelegramMediaCommand =
    { 0xf69e33df, 0x8067, 0x4cf5, { 0xa1, 0x44, 0x99, 0xb9, 0xc4, 0x73, 0x36, 0x44 } };
static const GUID CLSID_TypeMateBlackVideoCommand =
    { 0x9309b5ad, 0xcf62, 0x4d18, { 0x99, 0x75, 0xe4, 0x98, 0xb1, 0x60, 0xa4, 0x0f } };
static const GUID CLSID_TypeMateCleanAudioCommand =
    { 0xc6c3188f, 0xbb55, 0x47fc, { 0xa9, 0xb6, 0x21, 0x9c, 0x4f, 0x1c, 0x61, 0xb9 } };
static const GUID CLSID_TypeMateCleanVideoCommand =
    { 0x29bdaab8, 0x8772, 0x4046, { 0x99, 0x4f, 0x08, 0x32, 0xe2, 0xeb, 0x91, 0x32 } };
static const GUID CLSID_TypeMateCompressVlcCommand =
    { 0x814cea43, 0xbb98, 0x4efa, { 0xb5, 0x01, 0x49, 0xe6, 0x40, 0xed, 0x8f, 0x4d } };
static const GUID CLSID_TypeMateExportWordCommand =
    { 0x6ffa7bdf, 0xe230, 0x4e19, { 0xb0, 0x1d, 0x84, 0xfc, 0x03, 0x2b, 0x52, 0xd8 } };
static const WCHAR* const kAudioExts[] = {
    L".aac", L".aif", L".aiff", L".flac", L".m4a", L".mp3", L".oga", L".ogg", L".opus", L".wav", L".wma", NULL
};
static const WCHAR* const kVideoExts[] = {
    L".avi", L".m2t", L".m2ts", L".m4v", L".mkv", L".mov", L".mp4", L".mpeg", L".mpg", L".mts", L".webm", NULL
};
static const WCHAR* const kTelegramExtraExts[] = {
    L".3gp", L".amr", L".caf", L".flv", L".m4b", L".mka", L".mxf", L".ts", L".wavpack", L".wmv", L".wv", NULL
};

typedef enum MediaKind {
    NO_MEDIA = 0,
    AUDIO = 1,
    VIDEO = 2,
    MEDIA = AUDIO | VIDEO,
    TELEGRAM_MEDIA = 4,
    EXTENDED_MEDIA = MEDIA | TELEGRAM_MEDIA,
    TEXT_FILE = 8
} MediaKind;

typedef struct CommandDefinition {
    const GUID* clsid;
    const WCHAR* title;
    const WCHAR* argument;
    MediaKind kind;
    BOOL single;
    const WCHAR* tooltip;
    const char* introduction;
} CommandDefinition;

static const CommandDefinition kMenu = { &CLSID_TypeMateMenu, L"TypeMate", NULL, EXTENDED_MEDIA | TEXT_FILE, FALSE, NULL, NULL };
static const CommandDefinition kCommands[] = {
    { &CLSID_TypeMateCreateTextCommand, L"Создать одноимённый TXT (ФГ)", L"--create-text", MEDIA, FALSE,
        L"Создаёт рядом с записью фокус-группы TXT со вступлением модератора.", u8"Вступление модератора.\r\n\r\n" },
    { &CLSID_TypeMateCreateInterviewTextCommand, L"Создать одноимённый TXT (ГИ)", L"--create-text-interview", MEDIA, FALSE,
        L"Создаёт рядом с записью интервью TXT со вступлением интервьюера.", u8"Вступление интервьюера.\r\n\r\n" },
    { &CLSID_TypeMateTranscribeCommand, L"Расшифровать через ИИ", L"--transcribe", MEDIA, FALSE,
        L"Распознаёт речь в записи для подсказок при наборе в VS Code.", NULL },
    { &CLSID_TypeMateTelegramMediaCommand, L"Сжать для Telegram (до 2 ГБ)", L"--prepare-for-telegram", EXTENDED_MEDIA, TRUE,
        L"Копия аудио или видео для Telegram до 2 ГБ. При необходимости запись перекодируется.", NULL },
    { &CLSID_TypeMateBlackVideoCommand, L"Сделать MP4 с чёрным экраном", L"--media-tool blackVideo", AUDIO, TRUE,
        L"Создаёт видео для VLC. Субтитры с тем же именем копируются к новому файлу.", NULL },
    { &CLSID_TypeMateCleanAudioCommand, L"Убрать шум из аудио", L"--media-tool cleanAudio", AUDIO, TRUE, NULL, NULL },
    { &CLSID_TypeMateCleanVideoCommand, L"Убрать шум из видео", L"--media-tool cleanVideo", VIDEO, TRUE, NULL, NULL },
    { &CLSID_TypeMateCompressVlcCommand, L"Облегчить видео для VLC", L"--media-tool compressVlc", VIDEO, TRUE, NULL, NULL },
    { &CLSID_TypeMateExportWordCommand, L"В Word", L"--export-word", TEXT_FILE, TRUE,
        L"Сохраняет расшифровку в Word на рабочем столе и копирует СБП.", NULL }
};

typedef struct SingleSelection {
    IShellItemArray* items;
    MediaKind kind;
} SingleSelection;

typedef struct TypeMateCommand {
    IExplorerCommandVtbl* lpVtbl;
    LONG ref;
    const CommandDefinition* definition;
    SingleSelection selection;
} TypeMateCommand;

typedef struct TypeMateClassFactory {
    IClassFactoryVtbl* lpVtbl;
    LONG ref;
    const CommandDefinition* definition;
} TypeMateClassFactory;

static BOOL GetModuleDirectory(WCHAR* dir, DWORD cch)
{
    DWORD n = GetModuleFileNameW(g_hInst, dir, cch);
    if (n == 0 || n >= cch)
        return FALSE;
    return PathRemoveFileSpecW(dir);
}

static BOOL GetTypeMateExePath(WCHAR* exe, DWORD cch)
{
    WCHAR dir[MAX_PATH];
    dir[0] = 0;
    if (!GetModuleDirectory(dir, MAX_PATH))
        return FALSE;
    if (FAILED(StringCchPrintfW(exe, cch, L"%s\\TypeMate.exe", dir)))
        return FALSE;
    return PathFileExistsW(exe);
}

static BOOL GetTypeMateIconRef(WCHAR* icon, DWORD cch)
{
    WCHAR dir[MAX_PATH];
    WCHAR ico[MAX_PATH];
    WCHAR exe[MAX_PATH];
    dir[0] = 0;
    ico[0] = 0;
    exe[0] = 0;
    if (!GetModuleDirectory(dir, MAX_PATH))
        return FALSE;
    if (SUCCEEDED(StringCchPrintfW(ico, MAX_PATH, L"%s\\TypeMate.ico", dir)) && PathFileExistsW(ico))
        return SUCCEEDED(StringCchCopyW(icon, cch, ico));
    if (!GetTypeMateExePath(exe, MAX_PATH))
        return FALSE;
    return SUCCEEDED(StringCchPrintfW(icon, cch, L"%s,0", exe));
}

static BOOL CALLBACK CacheTypeMateIconRef(PINIT_ONCE once, PVOID parameter, PVOID* context)
{
    UNREFERENCED_PARAMETER(once);
    UNREFERENCED_PARAMETER(parameter);
    UNREFERENCED_PARAMETER(context);
    if (!GetTypeMateIconRef(g_iconRef, ARRAYSIZE(g_iconRef)))
        g_iconRef[0] = 0;
    return TRUE;
}

static BOOL HasExtension(const WCHAR* extension, const WCHAR* const* extensions)
{
    int i;
    for (i = 0; extensions[i]; ++i) {
        if (_wcsicmp(extension, extensions[i]) == 0)
            return TRUE;
    }
    return FALSE;
}

static MediaKind MediaKindForPath(const WCHAR* path)
{
    const WCHAR* ext;
    if (!path || !*path)
        return NO_MEDIA;
    ext = PathFindExtensionW(path);
    if (!ext || !*ext)
        return NO_MEDIA;
    if (HasExtension(ext, kAudioExts))
        return AUDIO;
    if (HasExtension(ext, kVideoExts))
        return VIDEO;
    if (_wcsicmp(ext, L".txt") == 0)
        return TEXT_FILE;
    return HasExtension(ext, kTelegramExtraExts) ? TELEGRAM_MEDIA : NO_MEDIA;
}

static PWSTR GetCommandItemPath(IShellItem* item, const CommandDefinition* definition)
{
    PWSTR path = NULL;
    SFGAOF attributes = 0;
    if (SUCCEEDED(item->lpVtbl->GetDisplayName(item, SIGDN_FILESYSPATH, &path))
            && (MediaKindForPath(path) & definition->kind)
            && (FAILED(item->lpVtbl->GetAttributes(item, SFGAO_FOLDER, &attributes))
                || !(attributes & SFGAO_FOLDER)))
        return path;
    CoTaskMemFree(path);
    return NULL;
}

static void SetSingleSelection(SingleSelection* selection, IShellItemArray* items, MediaKind kind)
{
    if (items)
        items->lpVtbl->AddRef(items);
    if (selection->items)
        selection->items->lpVtbl->Release(selection->items);
    selection->items = items;
    selection->kind = kind;
}

static MediaKind ReadSingleSelectionKind(IShellItemArray* items)
{
    IShellItem* item = NULL;
    PWSTR path;
    MediaKind kind;
    if (FAILED(items->lpVtbl->GetItemAt(items, 0, &item)) || !item)
        return NO_MEDIA;
    path = GetCommandItemPath(item, &kMenu);
    kind = MediaKindForPath(path);
    CoTaskMemFree(path);
    item->lpVtbl->Release(item);
    return kind;
}

static BOOL SelectionMatchesCommand(IShellItemArray* items, DWORD count, const CommandDefinition* definition)
{
    DWORD i;
    if (definition->single && count != 1)
        return FALSE;
    for (i = 0; i < count; ++i) {
        IShellItem* item = NULL;
        PWSTR path;
        if (FAILED(items->lpVtbl->GetItemAt(items, i, &item)) || !item)
            continue;
        path = GetCommandItemPath(item, definition);
        item->lpVtbl->Release(item);
        if (path) {
            BOOL eligible = definition != &kMenu || count == 1 || MediaKindForPath(path) != TEXT_FILE;
            CoTaskMemFree(path);
            if (eligible)
                return TRUE;
        }
    }
    return FALSE;
}

static BOOL CreateCompanionText(const WCHAR* mediaPath, const char* introduction)
{
    WCHAR textPath[32768];
    const WCHAR* fileName = PathFindFileNameW(mediaPath);
    const WCHAR* stemEnd = PathFindExtensionW(mediaPath);
    const WCHAR* defaultStem = L"";
    FILE_DISPOSITION_INFO removeOnClose = { TRUE };
    DWORD attributes;
    DWORD written = 0;
    DWORD length = (DWORD)lstrlenA(introduction);
    BOOL saved;
    HANDLE file;

    if (PathIsUNCW(mediaPath))
        return FALSE;
    attributes = GetFileAttributesW(mediaPath);
    if (attributes == INVALID_FILE_ATTRIBUTES || (attributes & FILE_ATTRIBUTE_DIRECTORY))
        return FALSE;

    /* Audio cleanup variants share the original recording's transcript. */
    while (stemEnd - fileName >= 9) {
        if (CompareStringOrdinal(stemEnd - 9, 9, L"_enhanced", 9, TRUE) == CSTR_EQUAL)
            stemEnd -= 9;
        else if (stemEnd - fileName >= 10 && CompareStringOrdinal(stemEnd - 10, 10, L"_enchanced", 10, TRUE) == CSTR_EQUAL)
            stemEnd -= 10;
        else
            break;
    }
    if (stemEnd == fileName)
        defaultStem = L"Расшифровка";
    if (FAILED(StringCchPrintfW(textPath, ARRAYSIZE(textPath), L"%.*s%s.txt", (int)(stemEnd - mediaPath), mediaPath, defaultStem)))
        return FALSE;

    file = CreateFileW(textPath, GENERIC_WRITE | DELETE, 0, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
    if (file == INVALID_HANDLE_VALUE)
        return FALSE;
    saved = WriteFile(file, introduction, length, &written, NULL) && written == length;
    if (!saved)
        SetFileInformationByHandle(file, FileDispositionInfo, &removeOnClose, sizeof(removeOnClose));
    CloseHandle(file);
    if (saved)
        SHChangeNotify(SHCNE_CREATE, SHCNF_PATHW, textPath, NULL);
    return saved;
}

static void LaunchTypeMateForItems(IShellItemArray* items, const CommandDefinition* definition)
{
    WCHAR exe[MAX_PATH];
    DWORD count = 0;
    DWORD i;
    exe[0] = 0;
    if (!items)
        return;
    if (FAILED(items->lpVtbl->GetCount(items, &count)) || count == 0)
        return;
    if (definition->single && count != 1)
        return;
    for (i = 0; i < count; ++i) {
        IShellItem* item = NULL;
        PWSTR path = NULL;
        HRESULT hr;
        WCHAR cmd[32768];
        STARTUPINFOW si;
        PROCESS_INFORMATION pi;
        if (FAILED(items->lpVtbl->GetItemAt(items, i, &item)) || !item)
            continue;
        path = GetCommandItemPath(item, definition);
        item->lpVtbl->Release(item);
        if (!path)
            continue;
        BOOL createdText = definition->introduction && CreateCompanionText(path, definition->introduction);
        if (!*exe && !GetTypeMateExePath(exe, ARRAYSIZE(exe))) {
            exe[0] = 0;
            CoTaskMemFree(path);
            continue;
        }
        const WCHAR* argument = definition->argument;
        if (createdText) {
            argument = L"--remember-transcript-duration";
        } else if (count == 1 && definition->introduction) {
            argument = definition->clsid == &CLSID_TypeMateCreateTextCommand ? L"--open-or-create-text" : L"--open-or-create-text-interview";
        }
        hr = StringCchPrintfW(cmd, ARRAYSIZE(cmd), L"\"%s\" %s \"%s\"", exe, argument, path);
        CoTaskMemFree(path);
        if (FAILED(hr))
            continue;
        ZeroMemory(&si, sizeof(si));
        si.cb = sizeof(si);
        ZeroMemory(&pi, sizeof(pi));
        if (CreateProcessW(exe, cmd, NULL, NULL, FALSE,
                CREATE_DEFAULT_ERROR_MODE | DETACHED_PROCESS, NULL, NULL, &si, &pi)) {
            CloseHandle(pi.hThread);
            CloseHandle(pi.hProcess);
        }
    }
}

static HRESULT STDMETHODCALLTYPE Command_QueryInterface(IExplorerCommand* This, REFIID riid, void** ppv);
static ULONG STDMETHODCALLTYPE Command_AddRef(IExplorerCommand* This);
static ULONG STDMETHODCALLTYPE Command_Release(IExplorerCommand* This);
static HRESULT STDMETHODCALLTYPE Command_GetTitle(IExplorerCommand* This, IShellItemArray* items, LPWSTR* name);
static HRESULT STDMETHODCALLTYPE Command_GetIcon(IExplorerCommand* This, IShellItemArray* items, LPWSTR* icon);
static HRESULT STDMETHODCALLTYPE Command_GetToolTip(IExplorerCommand* This, IShellItemArray* items, LPWSTR* tip);
static HRESULT STDMETHODCALLTYPE Command_GetCanonicalName(IExplorerCommand* This, GUID* guid);
static HRESULT STDMETHODCALLTYPE Command_GetState(IExplorerCommand* This, IShellItemArray* items, BOOL okToBeSlow, EXPCMDSTATE* state);
static HRESULT STDMETHODCALLTYPE Command_Invoke(IExplorerCommand* This, IShellItemArray* items, IBindCtx* bc);
static HRESULT STDMETHODCALLTYPE Command_GetFlags(IExplorerCommand* This, EXPCMDFLAGS* flags);
static HRESULT STDMETHODCALLTYPE Command_EnumSubCommands(IExplorerCommand* This, IEnumExplorerCommand** commands);
static HRESULT CreateCommandEnumerator(ULONG position, const SingleSelection* selection, IEnumExplorerCommand** enumerator);

static IExplorerCommandVtbl g_CommandVtbl = {
    Command_QueryInterface,
    Command_AddRef,
    Command_Release,
    Command_GetTitle,
    Command_GetIcon,
    Command_GetToolTip,
    Command_GetCanonicalName,
    Command_GetState,
    Command_Invoke,
    Command_GetFlags,
    Command_EnumSubCommands
};

static HRESULT STDMETHODCALLTYPE Command_QueryInterface(IExplorerCommand* This, REFIID riid, void** ppv)
{
    if (!ppv)
        return E_POINTER;
    *ppv = NULL;
    if (IsEqualIID(riid, &IID_IUnknown) || IsEqualIID(riid, &IID_IExplorerCommand)) {
        *ppv = This;
        Command_AddRef(This);
        return S_OK;
    }
    return E_NOINTERFACE;
}

static ULONG STDMETHODCALLTYPE Command_AddRef(IExplorerCommand* This)
{
    TypeMateCommand* self = (TypeMateCommand*)This;
    return (ULONG)InterlockedIncrement(&self->ref);
}

static ULONG STDMETHODCALLTYPE Command_Release(IExplorerCommand* This)
{
    TypeMateCommand* self = (TypeMateCommand*)This;
    LONG n = InterlockedDecrement(&self->ref);
    if (n == 0) {
        SetSingleSelection(&self->selection, NULL, NO_MEDIA);
        CoTaskMemFree(self);
        InterlockedDecrement(&g_moduleLocks);
    }
    return (ULONG)n;
}

static HRESULT STDMETHODCALLTYPE Command_GetTitle(IExplorerCommand* This, IShellItemArray* items, LPWSTR* name)
{
    TypeMateCommand* self = (TypeMateCommand*)This;
    UNREFERENCED_PARAMETER(items);
    return SHStrDupW(self->definition->title, name);
}

static HRESULT STDMETHODCALLTYPE Command_GetIcon(IExplorerCommand* This, IShellItemArray* items, LPWSTR* icon)
{
    UNREFERENCED_PARAMETER(This);
    UNREFERENCED_PARAMETER(items);
    InitOnceExecuteOnce(&g_iconRefInit, CacheTypeMateIconRef, NULL, NULL);
    if (!g_iconRef[0]) {
        *icon = NULL;
        return E_NOTIMPL;
    }
    return SHStrDupW(g_iconRef, icon);
}

static HRESULT STDMETHODCALLTYPE Command_GetToolTip(IExplorerCommand* This, IShellItemArray* items, LPWSTR* tip)
{
    TypeMateCommand* self = (TypeMateCommand*)This;
    UNREFERENCED_PARAMETER(items);
    if (self->definition->tooltip)
        return SHStrDupW(self->definition->tooltip, tip);
    *tip = NULL;
    return E_NOTIMPL;
}

static HRESULT STDMETHODCALLTYPE Command_GetCanonicalName(IExplorerCommand* This, GUID* guid)
{
    TypeMateCommand* self = (TypeMateCommand*)This;
    *guid = *self->definition->clsid;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE Command_GetState(IExplorerCommand* This, IShellItemArray* items, BOOL okToBeSlow, EXPCMDSTATE* state)
{
    TypeMateCommand* self = (TypeMateCommand*)This;
    DWORD count = 0;
    UNREFERENCED_PARAMETER(okToBeSlow);
    if (!state)
        return E_POINTER;
    if (items && items == self->selection.items) {
        *state = (self->selection.kind & self->definition->kind) ? ECS_ENABLED : ECS_HIDDEN;
        return S_OK;
    }
    if (items && FAILED(items->lpVtbl->GetCount(items, &count)))
        count = 0;
    if (self->definition == &kMenu) {
        // For a single item the children can reuse the parent's classification.
        MediaKind kind = count == 1 ? ReadSingleSelectionKind(items) : NO_MEDIA;
        SetSingleSelection(&self->selection, count == 1 ? items : NULL, kind);
        if (count == 1) {
            *state = kind != NO_MEDIA ? ECS_ENABLED : ECS_HIDDEN;
            return S_OK;
        }
    }
    *state = count && SelectionMatchesCommand(items, count, self->definition) ? ECS_ENABLED : ECS_HIDDEN;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE Command_Invoke(IExplorerCommand* This, IShellItemArray* items, IBindCtx* bc)
{
    TypeMateCommand* self = (TypeMateCommand*)This;
    UNREFERENCED_PARAMETER(bc);
    if (self->definition->argument)
        LaunchTypeMateForItems(items, self->definition);
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE Command_GetFlags(IExplorerCommand* This, EXPCMDFLAGS* flags)
{
    TypeMateCommand* self = (TypeMateCommand*)This;
    *flags = self->definition == &kMenu ? ECF_HASSUBCOMMANDS : ECF_DEFAULT;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE Command_EnumSubCommands(IExplorerCommand* This, IEnumExplorerCommand** commands)
{
    TypeMateCommand* self = (TypeMateCommand*)This;
    if (!commands)
        return E_POINTER;
    *commands = NULL;
    return self->definition == &kMenu ? CreateCommandEnumerator(0, &self->selection, commands) : E_NOTIMPL;
}

static TypeMateCommand* CreateCommand(const CommandDefinition* definition, const SingleSelection* selection)
{
    TypeMateCommand* cmd = (TypeMateCommand*)CoTaskMemAlloc(sizeof(TypeMateCommand));
    if (!cmd)
        return NULL;
    cmd->lpVtbl = &g_CommandVtbl;
    cmd->ref = 1;
    cmd->definition = definition;
    cmd->selection = (SingleSelection){ 0 };
    if (selection)
        SetSingleSelection(&cmd->selection, selection->items, selection->kind);
    InterlockedIncrement(&g_moduleLocks);
    return cmd;
}

typedef struct CommandEnumerator {
    IEnumExplorerCommandVtbl* lpVtbl;
    LONG ref;
    ULONG position;
    SingleSelection selection;
} CommandEnumerator;

static ULONG STDMETHODCALLTYPE Enumerator_AddRef(IEnumExplorerCommand* This)
{
    return (ULONG)InterlockedIncrement(&((CommandEnumerator*)This)->ref);
}

static ULONG STDMETHODCALLTYPE Enumerator_Release(IEnumExplorerCommand* This)
{
    CommandEnumerator* self = (CommandEnumerator*)This;
    ULONG count = (ULONG)InterlockedDecrement(&self->ref);
    if (!count) {
        SetSingleSelection(&self->selection, NULL, NO_MEDIA);
        CoTaskMemFree(self);
        InterlockedDecrement(&g_moduleLocks);
    }
    return count;
}

static HRESULT STDMETHODCALLTYPE Enumerator_QueryInterface(IEnumExplorerCommand* This, REFIID riid, void** ppv)
{
    if (!ppv)
        return E_POINTER;
    *ppv = NULL;
    if (!IsEqualIID(riid, &IID_IUnknown) && !IsEqualIID(riid, &IID_IEnumExplorerCommand))
        return E_NOINTERFACE;
    *ppv = This;
    Enumerator_AddRef(This);
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE Enumerator_Next(IEnumExplorerCommand* This, ULONG count, IExplorerCommand** commands, ULONG* fetched)
{
    CommandEnumerator* self = (CommandEnumerator*)This;
    ULONG index = 0;
    if (!commands || (!fetched && count != 1))
        return E_POINTER;
    if (fetched)
        *fetched = 0;
    while (index < count && self->position + index < ARRAYSIZE(kCommands)) {
        TypeMateCommand* command = CreateCommand(&kCommands[self->position + index], &self->selection);
        if (!command) {
            while (index > 0) {
                --index;
                Command_Release(commands[index]);
                commands[index] = NULL;
            }
            return E_OUTOFMEMORY;
        }
        commands[index++] = (IExplorerCommand*)command;
    }
    self->position += index;
    if (fetched)
        *fetched = index;
    return index == count ? S_OK : S_FALSE;
}

static HRESULT STDMETHODCALLTYPE Enumerator_Skip(IEnumExplorerCommand* This, ULONG count)
{
    CommandEnumerator* self = (CommandEnumerator*)This;
    ULONG remaining = (ULONG)ARRAYSIZE(kCommands) - self->position;
    self->position += count > remaining ? remaining : count;
    return count > remaining ? S_FALSE : S_OK;
}

static HRESULT STDMETHODCALLTYPE Enumerator_Reset(IEnumExplorerCommand* This)
{
    ((CommandEnumerator*)This)->position = 0;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE Enumerator_Clone(IEnumExplorerCommand* This, IEnumExplorerCommand** copy)
{
    CommandEnumerator* self = (CommandEnumerator*)This;
    return CreateCommandEnumerator(self->position, &self->selection, copy);
}

static IEnumExplorerCommandVtbl g_EnumeratorVtbl = {
    Enumerator_QueryInterface, Enumerator_AddRef, Enumerator_Release, Enumerator_Next,
    Enumerator_Skip, Enumerator_Reset, Enumerator_Clone
};

static HRESULT CreateCommandEnumerator(ULONG position, const SingleSelection* selection, IEnumExplorerCommand** enumerator)
{
    CommandEnumerator* self;
    if (!enumerator)
        return E_POINTER;
    *enumerator = NULL;
    self = (CommandEnumerator*)CoTaskMemAlloc(sizeof(CommandEnumerator));
    if (!self)
        return E_OUTOFMEMORY;
    self->lpVtbl = &g_EnumeratorVtbl;
    self->ref = 1;
    self->position = position;
    self->selection = (SingleSelection){ 0 };
    SetSingleSelection(&self->selection, selection->items, selection->kind);
    InterlockedIncrement(&g_moduleLocks);
    *enumerator = (IEnumExplorerCommand*)self;
    return S_OK;
}

static HRESULT STDMETHODCALLTYPE Factory_QueryInterface(IClassFactory* This, REFIID riid, void** ppv);
static ULONG STDMETHODCALLTYPE Factory_AddRef(IClassFactory* This);
static ULONG STDMETHODCALLTYPE Factory_Release(IClassFactory* This);
static HRESULT STDMETHODCALLTYPE Factory_CreateInstance(IClassFactory* This, IUnknown* outer, REFIID riid, void** ppv);
static HRESULT STDMETHODCALLTYPE Factory_LockServer(IClassFactory* This, BOOL lock);

static IClassFactoryVtbl g_FactoryVtbl = {
    Factory_QueryInterface,
    Factory_AddRef,
    Factory_Release,
    Factory_CreateInstance,
    Factory_LockServer
};

static HRESULT STDMETHODCALLTYPE Factory_QueryInterface(IClassFactory* This, REFIID riid, void** ppv)
{
    if (!ppv)
        return E_POINTER;
    *ppv = NULL;
    if (IsEqualIID(riid, &IID_IUnknown) || IsEqualIID(riid, &IID_IClassFactory)) {
        *ppv = This;
        Factory_AddRef(This);
        return S_OK;
    }
    return E_NOINTERFACE;
}

static ULONG STDMETHODCALLTYPE Factory_AddRef(IClassFactory* This)
{
    TypeMateClassFactory* self = (TypeMateClassFactory*)This;
    return (ULONG)InterlockedIncrement(&self->ref);
}

static ULONG STDMETHODCALLTYPE Factory_Release(IClassFactory* This)
{
    TypeMateClassFactory* self = (TypeMateClassFactory*)This;
    LONG n = InterlockedDecrement(&self->ref);
    if (n == 0) {
        CoTaskMemFree(self);
        InterlockedDecrement(&g_moduleLocks);
    }
    return (ULONG)n;
}

static HRESULT STDMETHODCALLTYPE Factory_CreateInstance(IClassFactory* This, IUnknown* outer, REFIID riid, void** ppv)
{
    TypeMateCommand* cmd;
    HRESULT hr;
    TypeMateClassFactory* self = (TypeMateClassFactory*)This;
    if (outer)
        return CLASS_E_NOAGGREGATION;
    cmd = CreateCommand(self->definition, NULL);
    if (!cmd)
        return E_OUTOFMEMORY;
    hr = Command_QueryInterface((IExplorerCommand*)cmd, riid, ppv);
    Command_Release((IExplorerCommand*)cmd);
    return hr;
}

static HRESULT STDMETHODCALLTYPE Factory_LockServer(IClassFactory* This, BOOL lock)
{
    UNREFERENCED_PARAMETER(This);
    if (lock)
        InterlockedIncrement(&g_moduleLocks);
    else
        InterlockedDecrement(&g_moduleLocks);
    return S_OK;
}

static TypeMateClassFactory* CreateFactory(const CommandDefinition* definition)
{
    TypeMateClassFactory* factory = (TypeMateClassFactory*)CoTaskMemAlloc(sizeof(TypeMateClassFactory));
    if (!factory)
        return NULL;
    factory->lpVtbl = &g_FactoryVtbl;
    factory->ref = 1;
    factory->definition = definition;
    InterlockedIncrement(&g_moduleLocks);
    return factory;
}

BOOL APIENTRY DllMain(HINSTANCE hModule, DWORD reason, LPVOID reserved)
{
    UNREFERENCED_PARAMETER(reserved);
    if (reason == DLL_PROCESS_ATTACH) {
        g_hInst = hModule;
        DisableThreadLibraryCalls(hModule);
    }
    return TRUE;
}

STDAPI DllCanUnloadNow(void)
{
    return g_moduleLocks == 0 ? S_OK : S_FALSE;
}

STDAPI DllGetClassObject(REFCLSID rclsid, REFIID riid, void** ppv)
{
    TypeMateClassFactory* factory;
    HRESULT hr;
    size_t i;
    const CommandDefinition* definition = NULL;
    if (IsEqualCLSID(rclsid, kMenu.clsid)) {
        definition = &kMenu;
    } else {
        for (i = 0; i < ARRAYSIZE(kCommands); ++i) {
            if (IsEqualCLSID(rclsid, kCommands[i].clsid)) {
                definition = &kCommands[i];
                break;
            }
        }
    }
    if (!definition)
        return CLASS_E_CLASSNOTAVAILABLE;
    factory = CreateFactory(definition);
    if (!factory)
        return E_OUTOFMEMORY;
    hr = Factory_QueryInterface((IClassFactory*)factory, riid, ppv);
    Factory_Release((IClassFactory*)factory);
    return hr;
}
