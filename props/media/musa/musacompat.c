#include <windows.h>
#include <winternl.h>
#include <tlhelp32.h>
#include <stdlib.h>

typedef struct {
    DWORD exit_status;
    void *teb;
    DWORD pid, tid;
    ULONG_PTR affinity;
    LONG priority, base_priority;
    void *last_argument;
    WORD syscall;
    FILETIME created, exited, kernel, user;
    void *start;
    FILETIME captured;
    DWORD flags;
    WORD suspended, context_size;
    CONTEXT *context;
} ThreadEntry;

typedef struct {
    size_t count;
    ThreadEntry *entries;
} Snapshot;

static DWORD read_thread(HANDLE thread, ThreadEntry *entry) {
    THREAD_BASIC_INFORMATION info;
    ULONG count;
    NTSTATUS status =
        NtQueryInformationThread(thread, ThreadBasicInformation, &info, sizeof(info), NULL);
    if (status < 0)
        return RtlNtStatusToDosError(status);
    status = NtQueryInformationThread(thread, ThreadSuspendCount, &count, sizeof(count), NULL);
    if (status < 0)
        return RtlNtStatusToDosError(status);
    entry->exit_status = info.ExitStatus;
    entry->teb = info.TebBaseAddress;
    entry->pid = HandleToULong(info.ClientId.UniqueProcess);
    entry->tid = HandleToULong(info.ClientId.UniqueThread);
    entry->affinity = info.AffinityMask;
    entry->priority = info.Priority;
    entry->base_priority = info.BasePriority;
    entry->suspended = count;
    GetSystemTimeAsFileTime(&entry->captured);
    GetThreadTimes(thread, &entry->created, &entry->exited, &entry->kernel, &entry->user);
    NtQueryInformationThread(thread, ThreadQuerySetWin32StartAddress, &entry->start,
                             sizeof(entry->start), NULL);
    return ERROR_SUCCESS;
}

#define API __declspec(dllexport) DWORD WINAPI
API PssFreeSnapshot(HANDLE owner, Snapshot *snap) {
    if (!snap || GetProcessId(owner) != GetCurrentProcessId())
        return ERROR_INVALID_PARAMETER;
    free(snap->entries);
    free(snap);
    return ERROR_SUCCESS;
}

API PssCaptureSnapshot(HANDLE process, DWORD flags, DWORD context_flags, Snapshot **out) {
    if (!out)
        return ERROR_INVALID_PARAMETER;
    *out = NULL;
    if (flags != 128 || context_flags)
        return ERROR_NOT_SUPPORTED;
    DWORD pid = GetProcessId(process);
    if (!pid)
        return GetLastError();
    HANDLE list = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
    if (list == INVALID_HANDLE_VALUE)
        return GetLastError();
    Snapshot *snap = calloc(1, sizeof(*snap));
    DWORD error = ERROR_SUCCESS;
    THREADENTRY32 item = {sizeof(item)};
    if (!snap) {
        CloseHandle(list);
        return ERROR_OUTOFMEMORY;
    }
    if (!Thread32First(list, &item))
        error = GetLastError();
    else
        do {
            if (item.th32OwnerProcessID != pid)
                continue;
            HANDLE thread = OpenThread(THREAD_QUERY_INFORMATION, FALSE, item.th32ThreadID);
            if (!thread) {
                error = GetLastError();
                break;
            }
            ThreadEntry entry = {0};
            error = read_thread(thread, &entry);
            CloseHandle(thread);
            if (error)
                break;
            if (entry.pid != pid) {
                error = ERROR_RETRY;
                break;
            }
            ThreadEntry *entries = realloc(snap->entries, (snap->count + 1) * sizeof(entry));
            if (!entries) {
                error = ERROR_OUTOFMEMORY;
                break;
            }
            snap->entries = entries;
            entries[snap->count++] = entry;
        } while (Thread32Next(list, &item));
    if (!error && GetLastError() != ERROR_NO_MORE_FILES)
        error = GetLastError();
    CloseHandle(list);
    if (!error && !snap->count)
        error = ERROR_NOT_FOUND;
    if (error) {
        PssFreeSnapshot(GetCurrentProcess(), snap);
        return error;
    }
    *out = snap;
    return ERROR_SUCCESS;
}

API PssWalkMarkerCreate(void *allocator, size_t **marker) {
    if (allocator)
        return ERROR_NOT_SUPPORTED;
    if (!marker)
        return ERROR_INVALID_PARAMETER;
    *marker = calloc(1, sizeof(size_t));
    return *marker ? ERROR_SUCCESS : ERROR_OUTOFMEMORY;
}
API PssWalkMarkerFree(size_t *marker) {
    free(marker);
    return ERROR_SUCCESS;
}
API PssWalkSnapshot(Snapshot *snap, DWORD kind, size_t *marker, void *out, DWORD size) {
    if (!snap || !marker || !out)
        return ERROR_INVALID_PARAMETER;
    if (kind != 3)
        return ERROR_NOT_SUPPORTED;
    if (size < sizeof(ThreadEntry))
        return ERROR_INSUFFICIENT_BUFFER;
    if (*marker >= snap->count)
        return ERROR_NO_MORE_ITEMS;
    *(ThreadEntry *)out = snap->entries[(*marker)++];
    return ERROR_SUCCESS;
}

// Wine has no per-process CPU set selection. The default list is empty.
__declspec(dllexport) BOOL WINAPI GetProcessDefaultCpuSets(HANDLE process, ULONG *ids,
                                                           ULONG capacity, ULONG *required) {
    if (!required) {
        SetLastError(ERROR_INVALID_PARAMETER);
        return FALSE;
    }
    *required = 0;
    return TRUE;
}
