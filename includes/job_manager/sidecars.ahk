    static SyncSubtitleSidecars(job, subtitlePath := "") {
        if !IsObject(job)
            return false

        if (subtitlePath = "")
            subtitlePath := this.SubtitlePathForJob(job)
        if (subtitlePath = "" || !FileExist(subtitlePath))
            return false

        synced := false
        for mediaPath in this.SubtitleSyncMediaPaths(job) {
            targetPath := this.SyncSubtitleSidecarForMedia(job, mediaPath, subtitlePath)
            if (targetPath != "" && this.PathKey(targetPath) != this.PathKey(subtitlePath))
                synced := true
        }

        vlcTargetPath := this.SyncVlcSubtitleSidecar(job, subtitlePath)
        if (vlcTargetPath != "" && this.PathKey(vlcTargetPath) != this.PathKey(subtitlePath))
            synced := true
        return synced
    }

    static RemoveGeneratedExternalSubtitleSidecars(job, subtitlePath := "") {
        if !IsObject(job)
            return false

        ; Enumerate committed metadata even when the file is temporarily locked and
        ; cannot be validated. Deleting the job directory while such a record
        ; remains would orphan a stale generated sibling as apparently user-owned.
        for sidecarPath in this.OwnedSubtitleSidecarPaths(job) {
            ; Job-directory and AppData files have their own bounded cleanup. This
            ; routine removes only exact V2-owned external siblings.
            if this.IsInternalSubtitleSidecar(job, sidecarPath)
                continue
            this.DeleteOwnedSubtitleSidecar(job, sidecarPath)
        }

        ; Success means there is no external ownership record left to lose, not
        ; merely that at least one file happened to be deleted.
        for sidecarPath in this.OwnedSubtitleSidecarPaths(job) {
            if !this.IsInternalSubtitleSidecar(job, sidecarPath)
                return false
        }
        return true
    }

    static OwnedSubtitleSidecarPaths(job) {
        paths := []
        if !IsObject(job) || !this.IsValidJobId(job.id) || !DirExist(this.JobDir(job.id))
            return paths

        infoPath := this.JobInfoPath(job.id)
        section := this.SubtitleSidecarOwnershipSection()
        try count := Integer(IniRead(infoPath, section, "count", "0"))
        catch
            count := 0
        count := Min(Max(count, 0), 64)
        seen := Map()
        Loop count {
            if IniRead(infoPath, section, "owned" A_Index, "0") != "1"
                continue
            sidecarPath := IniRead(infoPath, section, "path" A_Index, "")
            key := this.PathKey(sidecarPath)
            if (key = "" || seen.Has(key))
                continue
            seen[key] := true
            paths.Push(sidecarPath)
        }
        return paths
    }

    static WaitForGeneratedExternalSubtitleSidecarCleanup(job, timeoutMs := 1500) {
        if !IsObject(job)
            return false

        deadline := A_TickCount + Max(0, timeoutMs)
        loop {
            if this.RemoveGeneratedExternalSubtitleSidecars(job)
                return true
            if (A_TickCount >= deadline)
                return false
            Sleep(100)
        }
    }

    ; Best-effort cleanup for job deletion: remove owned external SRT when possible,
    ; otherwise drop ownership so a locked editor/VLC file cannot block deleting the card.
    static CleanupExternalSubtitleSidecarsForJobDelete(job, timeoutMs := 1500) {
        if !IsObject(job)
            return { ok: false, forced: false, leftoverPaths: [] }

        if this.WaitForGeneratedExternalSubtitleSidecarCleanup(job, timeoutMs)
            return { ok: true, forced: false, leftoverPaths: [] }

        leftoverPaths := []
        for sidecarPath in this.OwnedSubtitleSidecarPaths(job) {
            if this.IsInternalSubtitleSidecar(job, sidecarPath)
                continue
            if this.DeleteOwnedSubtitleSidecar(job, sidecarPath)
                continue
            if FileExist(sidecarPath)
                leftoverPaths.Push(sidecarPath)
            this.ClearSubtitleSidecarOwnership(job.id, sidecarPath)
        }

        return {
            ok: true,
            forced: leftoverPaths.Length > 0,
            leftoverPaths: leftoverPaths
        }
    }

    static IsPathUnderDir(dirKey, path) {
        pathKey := this.PathKey(path)
        if (dirKey = "" || pathKey = "")
            return false

        prefix := dirKey "\"
        return pathKey = dirKey
            || (StrLen(pathKey) > StrLen(prefix) && SubStr(pathKey, 1, StrLen(prefix)) = prefix)
    }

    static SubtitleContentEqual(left, right) {
        return StrCompare(this.NormalizeSubtitleContentForCompare(left), this.NormalizeSubtitleContentForCompare(right),
        true) = 0
    }

    static NormalizeSubtitleContentForCompare(content) {
        normalized := StrReplace(content, "`r`n", "`n")
        normalized := StrReplace(normalized, "`r", "`n")
        return Trim(normalized)
    }

    static RemoveGeneratedSourceSubtitleSidecar(job, subtitlePath := "") {
        if !IsObject(job)
            return false

        ; Leave previously exported Desktop files in place.
        if this.IsDesktopMediaPath(job.sourcePath)
            return false

        if (subtitlePath = "")
            subtitlePath := this.SubtitlePathForJob(job)
        if (subtitlePath = "" || !FileExist(subtitlePath))
            return false

        sourceSidecarPath := this.SidecarSubtitlePathForMedia(job.sourcePath, subtitlePath)
        if (sourceSidecarPath = "" || this.PathKey(sourceSidecarPath) = this.PathKey(subtitlePath))
            return false
        return this.DeleteOwnedSubtitleSidecar(job, sourceSidecarPath)
    }

    static IsDesktopMediaPath(path) {
        if (path = "" || !FileExist(path))
            return false
        return this.IsPathUnderDir(this.PathKey(A_Desktop), path)
    }

    static IsInternalSubtitleSidecar(job, sidecarPath) {
        if !IsObject(job) || sidecarPath = ""
            return false

        jobDir := job.HasOwnProp("dir") && job.dir != "" ? job.dir : this.JobDir(job.id)
        return this.IsPathUnderDir(this.PathKey(jobDir), sidecarPath)
            || this.IsPathUnderDir(this.PathKey(AppPaths.VlcSubtitlesDir()), sidecarPath)
    }

    static SubtitleSidecarOwnershipSection() {
        return "SubtitleSidecarOwnershipV2"
    }

    static SubtitleSidecarOwnershipSlot(jobId, sidecarPath, create := false) {
        if !this.IsValidJobId(jobId) || !DirExist(this.JobDir(jobId))
            return false
        sidecarKey := this.PathKey(sidecarPath)
        if (sidecarKey = "")
            return false

        infoPath := this.JobInfoPath(jobId)
        section := this.SubtitleSidecarOwnershipSection()
        try count := Integer(IniRead(infoPath, section, "count", "0"))
        catch
            count := 0
        count := Min(Max(count, 0), 64)
        reusableSlot := 0
        Loop count {
            storedPath := IniRead(infoPath, section, "path" A_Index, "")
            if (storedPath = "" && reusableSlot = 0)
                reusableSlot := A_Index
            if (this.PathKey(storedPath) = sidecarKey)
                return A_Index
        }

        if !create
            return 0
        slot := reusableSlot != 0 ? reusableSlot : count + 1
        if (slot > 64)
            return 0
        if (slot > count)
            IniWrite(slot, infoPath, section, "count")
        IniWrite(sidecarPath, infoPath, section, "path" slot)
        return slot
    }

    static ClearSubtitleSidecarOwnership(jobId, sidecarPath) {
        slot := this.SubtitleSidecarOwnershipSlot(jobId, sidecarPath)
        if !slot
            return false

        infoPath := this.JobInfoPath(jobId)
        section := this.SubtitleSidecarOwnershipSection()
        ; `owned` is the commit flag. Clear it first so a partial INI update fails closed.
        IniWrite("0", infoPath, section, "owned" slot)
        IniWrite("", infoPath, section, "sourceRevision" slot)
        IniWrite("", infoPath, section, "targetRevision" slot)
        IniWrite("", infoPath, section, "targetIdentity" slot)
        return true
    }

    static SubtitleSidecarOwnershipRecord(job, sidecarPath, revokeInvalid := true) {
        if !IsObject(job)
            return false
        slot := this.SubtitleSidecarOwnershipSlot(job.id, sidecarPath)
        if !slot
            return false

        infoPath := this.JobInfoPath(job.id)
        section := this.SubtitleSidecarOwnershipSection()
        if IniRead(infoPath, section, "owned" slot, "0") != "1"
            return false

        storedPath := IniRead(infoPath, section, "path" slot, "")
        sourceRevision := IniRead(infoPath, section, "sourceRevision" slot, "")
        targetRevision := IniRead(infoPath, section, "targetRevision" slot, "")
        targetIdentity := IniRead(infoPath, section, "targetIdentity" slot, "")
        metadataValid := this.PathKey(storedPath) = this.PathKey(sidecarPath)
            && sourceRevision != ""
            && targetRevision != ""
            && targetIdentity != ""
        if !metadataValid {
            if revokeInvalid
                this.ClearSubtitleSidecarOwnership(job.id, sidecarPath)
            return false
        }

        ; Ownership validation is tri-state. A sharing violation from VLC, an
        ; editor, or antivirus means "not verifiable now", not "user replaced the
        ; file". Preserve the record so a later sync/cleanup can retry. Only a
        ; confirmed missing file or a successfully read exact-object mismatch may
        ; revoke ownership.
        targetHandle := this.OpenSubtitleFileHandle(sidecarPath, 0x80000080, 0x1) ; READ|READ_ATTRIBUTES
        openError := A_LastError
        if !targetHandle {
            if (revokeInvalid && (openError = 2 || openError = 3)) ; FILE/PATH_NOT_FOUND
                this.ClearSubtitleSidecarOwnership(job.id, sidecarPath)
            return false
        }

        observedRevision := ""
        observedIdentity := ""
        pathIdentity := ""
        try {
            observedRevision := this.SubtitleFileRevisionFromHandle(targetHandle)
            observedIdentity := this.WindowsFileIdentityChangeMarkerFromHandle(targetHandle)
            pathIdentity := this.WindowsFileIdentityChangeMarker(sidecarPath)
        } finally {
            DllCall("CloseHandle", "Ptr", targetHandle)
        }

        ; An API/read failure is likewise inconclusive. The locked handle and path
        ; identity must both be observable before a mismatch is authoritative.
        if (observedRevision = "" || observedIdentity = "" || pathIdentity = "")
            return false

        if (targetRevision != observedRevision
            || targetIdentity != observedIdentity
            || pathIdentity != observedIdentity) {
            if revokeInvalid
                this.ClearSubtitleSidecarOwnership(job.id, sidecarPath)
            return false
        }

        return {
            slot: slot,
            sourceRevision: sourceRevision,
            targetRevision: targetRevision,
            targetIdentity: targetIdentity
        }
    }

    static IsSubtitleSidecarOwned(job, sidecarPath) {
        return IsObject(this.SubtitleSidecarOwnershipRecord(job, sidecarPath))
    }

    static RecordSubtitleSidecarOwnership(job, sourcePath, sidecarPath, expectedSourceRevision,
        sourceHandle := 0, targetHandle := 0) {
        ; Ownership may be committed only while TypeMate still holds the exact source
        ; and target objects without FILE_SHARE_WRITE/DELETE. A path-only call could
        ; adopt a byte-identical user replacement created after our copy.
        if (!IsObject(job) || expectedSourceRevision = "" || !sourceHandle || !targetHandle)
            return false

        sourceRevision := this.SubtitleFileRevisionFromHandle(sourceHandle)
        targetRevision := this.SubtitleFileRevisionFromHandle(targetHandle)
        targetIdentity := this.WindowsFileIdentityChangeMarkerFromHandle(targetHandle)
        pathIdentity := this.WindowsFileIdentityChangeMarker(sidecarPath)
        if (sourceRevision != expectedSourceRevision
            || targetRevision != expectedSourceRevision
            || targetIdentity = ""
            || pathIdentity != targetIdentity
            || !this.FileHandlesHaveSameContent(sourceHandle, targetHandle)) {
            return false
        }

        ; Recheck after byte comparison, still under the same locked handles.
        if (this.SubtitleFileRevisionFromHandle(sourceHandle) != expectedSourceRevision
            || this.SubtitleFileRevisionFromHandle(targetHandle) != expectedSourceRevision
            || this.WindowsFileIdentityChangeMarkerFromHandle(targetHandle) != targetIdentity
            || this.WindowsFileIdentityChangeMarker(sidecarPath) != targetIdentity) {
            return false
        }

        slot := this.SubtitleSidecarOwnershipSlot(job.id, sidecarPath, true)
        if !slot
            return false
        infoPath := this.JobInfoPath(job.id)
        section := this.SubtitleSidecarOwnershipSection()
        IniWrite("0", infoPath, section, "owned" slot)
        IniWrite(sidecarPath, infoPath, section, "path" slot)
        IniWrite(expectedSourceRevision, infoPath, section, "sourceRevision" slot)
        IniWrite(expectedSourceRevision, infoPath, section, "targetRevision" slot)
        IniWrite(targetIdentity, infoPath, section, "targetIdentity" slot)
        IniWrite("1", infoPath, section, "owned" slot)

        ; Do not call IsSubtitleSidecarOwned here: it reopens the target for
        ; GENERIC_READ while our writer deliberately denies FILE_SHARE_WRITE.
        ; Verify both the persisted record and the same locked file objects instead.
        recordMatches := IniRead(infoPath, section, "owned" slot, "0") = "1"
            && this.PathKey(IniRead(infoPath, section, "path" slot, "")) = this.PathKey(sidecarPath)
            && IniRead(infoPath, section, "sourceRevision" slot, "") = expectedSourceRevision
            && IniRead(infoPath, section, "targetRevision" slot, "") = expectedSourceRevision
            && IniRead(infoPath, section, "targetIdentity" slot, "") = targetIdentity
        handlesStillMatch := this.SubtitleFileRevisionFromHandle(sourceHandle) = expectedSourceRevision
            && this.SubtitleFileRevisionFromHandle(targetHandle) = expectedSourceRevision
            && this.WindowsFileIdentityChangeMarkerFromHandle(targetHandle) = targetIdentity
            && this.WindowsFileIdentityChangeMarker(sidecarPath) = targetIdentity
        if recordMatches && handlesStillMatch
            return true

        this.ClearSubtitleSidecarOwnership(job.id, sidecarPath)
        return false
    }

    static OpenSubtitleFileHandle(path, desiredAccess := 0x80, shareMode := 0x7, creationDisposition := 3) {
        if (path = "")
            return 0
        handle := DllCall("CreateFileW", "WStr", path, "UInt", desiredAccess, "UInt", shareMode, "Ptr", 0,
            "UInt", creationDisposition, "UInt", 0x02000000, "Ptr", 0, "Ptr")
        return (handle = -1 || handle = 0) ? 0 : handle
    }

    static DeleteSubtitleFileHandle(handle) {
        if !handle
            return false
        disposition := Buffer(1, 0)
        NumPut("UChar", 1, disposition, 0)
        return DllCall("SetFileInformationByHandle", "Ptr", handle, "Int", 4, "Ptr", disposition.Ptr,
            "UInt", disposition.Size, "Int") != 0
    }

    static BufferHex(buffer, offset, length) {
        value := ""
        Loop length
            value .= Format("{:02X}", NumGet(buffer, offset + A_Index - 1, "UChar"))
        return value
    }

    static WindowsFileIdentityChangeMarkerFromHandle(handle) {
        if !handle
            return ""

        basicInfo := Buffer(40, 0)
        fileIdInfo := Buffer(24, 0)
        if !DllCall("GetFileInformationByHandleEx", "Ptr", handle, "Int", 0, "Ptr", basicInfo.Ptr,
            "UInt", basicInfo.Size, "Int")
            return ""
        if !DllCall("GetFileInformationByHandleEx", "Ptr", handle, "Int", 18, "Ptr", fileIdInfo.Ptr,
            "UInt", fileIdInfo.Size, "Int")
            return ""

        volumeId := this.BufferHex(fileIdInfo, 0, 8)
        fileId := this.BufferHex(fileIdInfo, 8, 16)
        changeTime := this.BufferHex(basicInfo, 24, 8)
        return volumeId ":" fileId ":" changeTime
    }

    static WindowsFileIdentityChangeMarker(path) {
        handle := this.OpenSubtitleFileHandle(path)
        if !handle
            return ""
        try return this.WindowsFileIdentityChangeMarkerFromHandle(handle)
        finally DllCall("CloseHandle", "Ptr", handle)
    }

    static CopySubtitleFileHandles(sourceHandle, targetHandle) {
        if !sourceHandle || !targetHandle
            return false

        newPosition := 0
        if !DllCall("SetFilePointerEx", "Ptr", sourceHandle, "Int64", 0, "Int64*", &newPosition, "UInt", 0,
            "Int")
            return false
        if !DllCall("SetFilePointerEx", "Ptr", targetHandle, "Int64", 0, "Int64*", &newPosition, "UInt", 0,
            "Int")
            return false
        if !DllCall("SetEndOfFile", "Ptr", targetHandle, "Int")
            return false

        chunk := Buffer(65536)
        loop {
            bytesRead := 0
            if !DllCall("ReadFile", "Ptr", sourceHandle, "Ptr", chunk.Ptr, "UInt", chunk.Size, "UInt*", &bytesRead,
                "Ptr", 0, "Int")
                return false
            if (bytesRead = 0)
                break

            writtenTotal := 0
            while (writtenTotal < bytesRead) {
                bytesWritten := 0
                if !DllCall("WriteFile", "Ptr", targetHandle, "Ptr", chunk.Ptr + writtenTotal,
                    "UInt", bytesRead - writtenTotal, "UInt*", &bytesWritten, "Ptr", 0, "Int")
                    return false
                if (bytesWritten = 0)
                    return false
                writtenTotal += bytesWritten
            }
        }
        return DllCall("FlushFileBuffers", "Ptr", targetHandle, "Int") != 0
    }

    static OverwriteOwnedSubtitleSidecar(job, sourcePath, sidecarPath, expectedSourceRevision) {
        record := this.SubtitleSidecarOwnershipRecord(job, sidecarPath)
        if !IsObject(record) || expectedSourceRevision = ""
            return false

        ; Deny writers and deletion while validating and updating the exact owned file
        ; object. If VLC or another process already has an incompatible handle, retry
        ; later instead of weakening the ownership guarantee.
        sourceHandle := this.OpenSubtitleFileHandle(sourcePath, 0x80000000, 0x1) ; GENERIC_READ, FILE_SHARE_READ
        if !sourceHandle
            return false
        ; DELETE access is acquired before validation. If an in-place write cannot
        ; be committed, the exact held object can then be removed without a path
        ; race, allowing the next sync to recreate it with CREATE_NEW.
        targetHandle := this.OpenSubtitleFileHandle(sidecarPath, 0xC0010000, 0x1) ; READ|WRITE|DELETE
        if !targetHandle {
            DllCall("CloseHandle", "Ptr", sourceHandle)
            return false
        }

        committed := false
        mutationStarted := false
        try {
            handleIdentity := this.WindowsFileIdentityChangeMarkerFromHandle(targetHandle)
            if (handleIdentity = "" || handleIdentity != record.targetIdentity
                || this.WindowsFileIdentityChangeMarker(sidecarPath) != handleIdentity
                || this.SubtitleFileRevisionFromHandle(targetHandle) != record.targetRevision
                || this.SubtitleFileRevisionFromHandle(sourceHandle) != expectedSourceRevision)
                return false

            ; From this point a crash must leave the record unowned, never stale-owned.
            if !this.ClearSubtitleSidecarOwnership(job.id, sidecarPath)
                return false
            mutationStarted := true
            if !this.CopySubtitleFileHandles(sourceHandle, targetHandle)
                return false
            committed := this.RecordSubtitleSidecarOwnership(
                job,
                sourcePath,
                sidecarPath,
                expectedSourceRevision,
                sourceHandle,
                targetHandle
            )
        } finally {
            if (mutationStarted && !committed) {
                this.DeleteSubtitleFileHandle(targetHandle)
                try this.ClearSubtitleSidecarOwnership(job.id, sidecarPath)
            }
            DllCall("CloseHandle", "Ptr", targetHandle)
            DllCall("CloseHandle", "Ptr", sourceHandle)
        }
        return committed && this.IsSubtitleSidecarOwned(job, sidecarPath)
    }

    static CreateOwnedSubtitleSidecar(job, sourcePath, sidecarPath, expectedSourceRevision) {
        if !IsObject(job) || expectedSourceRevision = ""
            return false

        sourceHandle := this.OpenSubtitleFileHandle(sourcePath, 0x80000000, 0x1)
        if !sourceHandle
            return false
        ; CREATE_NEW is the atomic exists check. DELETE access lets a failed copy
        ; remove only this exact newly-created object by handle.
        targetHandle := this.OpenSubtitleFileHandle(sidecarPath, 0xC0010000, 0x1, 1)
        if !targetHandle {
            DllCall("CloseHandle", "Ptr", sourceHandle)
            return false
        }

        committed := false
        try {
            if (this.SubtitleFileRevisionFromHandle(sourceHandle) != expectedSourceRevision)
                return false
            if !this.CopySubtitleFileHandles(sourceHandle, targetHandle)
                return false
            committed := this.RecordSubtitleSidecarOwnership(
                job,
                sourcePath,
                sidecarPath,
                expectedSourceRevision,
                sourceHandle,
                targetHandle
            )
        } finally {
            if !committed {
                this.DeleteSubtitleFileHandle(targetHandle)
                try this.ClearSubtitleSidecarOwnership(job.id, sidecarPath)
            }
            DllCall("CloseHandle", "Ptr", targetHandle)
            DllCall("CloseHandle", "Ptr", sourceHandle)
        }
        return committed && this.IsSubtitleSidecarOwned(job, sidecarPath)
    }

    static DeleteOwnedSubtitleSidecar(job, sidecarPath) {
        record := this.SubtitleSidecarOwnershipRecord(job, sidecarPath)
        if !IsObject(record)
            return false

        ; Delete the verified file object by handle, not a path that can be swapped
        ; between the ownership check and FileDelete.
        handle := this.OpenSubtitleFileHandle(sidecarPath, 0x80010080, 0x1) ; READ | DELETE | READ_ATTRIBUTES
        if !handle {
            this.SubtitleSidecarOwnershipRecord(job, sidecarPath)
            return false
        }

        deleted := false
        try {
            handleIdentity := this.WindowsFileIdentityChangeMarkerFromHandle(handle)
            pathIdentity := this.WindowsFileIdentityChangeMarker(sidecarPath)
            if (handleIdentity = "" || handleIdentity != record.targetIdentity || pathIdentity != handleIdentity)
                return false
            if (this.SubtitleFileRevisionFromHandle(handle) != record.targetRevision)
                return false
            if (this.WindowsFileIdentityChangeMarkerFromHandle(handle) != handleIdentity
                || this.WindowsFileIdentityChangeMarker(sidecarPath) != handleIdentity)
                return false

            deleted := this.DeleteSubtitleFileHandle(handle)
        } finally {
            DllCall("CloseHandle", "Ptr", handle)
            if deleted
                this.ClearSubtitleSidecarOwnership(job.id, sidecarPath)
        }
        return deleted
    }

    static SyncVlcSubtitleSidecar(job, subtitlePath := "") {
        if !IsObject(job)
            return ""

        if (subtitlePath = "")
            subtitlePath := this.SubtitlePathForJob(job)
        if (subtitlePath = "" || !FileExist(subtitlePath))
            return ""

        expectedSourceRevision := this.SubtitleFileRevision(subtitlePath)
        if (expectedSourceRevision = "")
            return ""

        targetPath := this.VlcSubtitleSidecarPathForRevision(job, subtitlePath, expectedSourceRevision)
        if (targetPath = "")
            return ""

        if this.EnsureSubtitleSidecar(subtitlePath, targetPath, expectedSourceRevision) {
            this.RemoveOldVlcSubtitleSidecars(job, targetPath)
            return targetPath
        }

        return ""
    }

    static RemoveGeneratedVlcSubtitleSidecar(job, subtitlePath := "") {
        if !IsObject(job)
            return false

        return this.RemoveOldVlcSubtitleSidecars(job)
    }

    static VlcSubtitleSidecarPath(job, subtitlePath) {
        revision := this.SubtitleFileRevision(subtitlePath)
        return revision != "" ? this.VlcSubtitleSidecarPathForRevision(job, subtitlePath, revision) : ""
    }

    static VlcSubtitleSidecarPathForRevision(job, subtitlePath, revision) {
        if !IsObject(job)
            return ""
        if (revision = "")
            return ""

        SplitPath(subtitlePath, , , &subtitleExt)
        if (subtitleExt = "")
            subtitleExt := "srt"

        nameNoExt := this.VlcSubtitleSidecarNameNoExt(job)
        if (nameNoExt = "")
            return ""

        DirCreate(AppPaths.VlcSubtitlesDir())
        return AppPaths.VlcSubtitlesDir() "\" nameNoExt ".typemate-" revision "." subtitleExt
    }

    static SubtitleFileRevision(path) {
        if (path = "" || !FileExist(path))
            return ""

        ; One handle denies writers/deletion while both digest and byte count are
        ; sampled, preventing hash(B)-size(A) under atomic editor saves.
        handle := this.OpenSubtitleFileHandle(path, 0x80000000, 0x1)
        if !handle
            return ""
        try return this.SubtitleFileRevisionFromHandle(handle)
        finally DllCall("CloseHandle", "Ptr", handle)
    }

    static SubtitleFileRevisionFromHandle(fileHandle) {
        if !fileHandle
            return ""
        algorithm := 0
        hashHandle := 0
        if DllCall("bcrypt\BCryptOpenAlgorithmProvider", "Ptr*", &algorithm, "WStr", "SHA256", "Ptr", 0,
            "UInt", 0, "UInt") != 0
            return ""

        try {
            objectLengthBuffer := Buffer(4, 0)
            digestLengthBuffer := Buffer(4, 0)
            resultLength := 0
            if DllCall("bcrypt\BCryptGetProperty", "Ptr", algorithm, "WStr", "ObjectLength", "Ptr",
                objectLengthBuffer.Ptr, "UInt", objectLengthBuffer.Size, "UInt*", &resultLength, "UInt", 0, "UInt") != 0
                return ""
            if DllCall("bcrypt\BCryptGetProperty", "Ptr", algorithm, "WStr", "HashDigestLength", "Ptr",
                digestLengthBuffer.Ptr, "UInt", digestLengthBuffer.Size, "UInt*", &resultLength, "UInt", 0, "UInt") != 0
                return ""

            objectLength := NumGet(objectLengthBuffer, 0, "UInt")
            digestLength := NumGet(digestLengthBuffer, 0, "UInt")
            if (objectLength = 0 || digestLength = 0)
                return ""

            hashObject := Buffer(objectLength, 0)
            digest := Buffer(digestLength, 0)
            if DllCall("bcrypt\BCryptCreateHash", "Ptr", algorithm, "Ptr*", &hashHandle, "Ptr", hashObject.Ptr,
                "UInt", hashObject.Size, "Ptr", 0, "UInt", 0, "UInt", 0, "UInt") != 0
                return ""

            newPosition := 0
            if !DllCall("SetFilePointerEx", "Ptr", fileHandle, "Int64", 0, "Int64*", &newPosition, "UInt", 0,
                "Int")
                return ""

            chunkSize := 65536
            chunk := Buffer(chunkSize)
            byteCount := 0
            loop {
                bytesRead := 0
                if !DllCall("ReadFile", "Ptr", fileHandle, "Ptr", chunk.Ptr, "UInt", chunk.Size,
                    "UInt*", &bytesRead, "Ptr", 0, "Int")
                    return ""
                if (bytesRead = 0)
                    break
                if DllCall("bcrypt\BCryptHashData", "Ptr", hashHandle, "Ptr", chunk.Ptr, "UInt", bytesRead,
                    "UInt", 0, "UInt") != 0
                    return ""
                byteCount += bytesRead
            }

            if DllCall("bcrypt\BCryptFinishHash", "Ptr", hashHandle, "Ptr", digest.Ptr, "UInt", digest.Size,
                "UInt", 0, "UInt") != 0
                return ""

            hash := ""
            Loop digest.Size
                hash .= Format("{:02X}", NumGet(digest, A_Index - 1, "UChar"))
            return hash "-" byteCount
        } finally {
            if hashHandle
                DllCall("bcrypt\BCryptDestroyHash", "Ptr", hashHandle)
            if algorithm
                DllCall("bcrypt\BCryptCloseAlgorithmProvider", "Ptr", algorithm, "UInt", 0)
        }

        return ""
    }

    static VlcSubtitleSidecarNameNoExt(job) {
        if !IsObject(job)
            return ""

        ; ASCII job id keeps the HTTP track identity stable across locales and VLC versions.
        if (job.id != "")
            return job.id

        nameNoExt := job.mediaBaseName != "" ? job.mediaBaseName : job.name
        if (nameNoExt = "") {
            SplitPath(job.sourcePath, , , , &sourceNameNoExt)
            nameNoExt := sourceNameNoExt
        }
        return nameNoExt
    }

    static VlcSubtitleSidecarCleanupNames(job) {
        names := []
        seen := Map()
        if !IsObject(job)
            return names

        for candidate in [job.id, job.mediaBaseName, job.name] {
            name := Trim(candidate)
            if (name = "" || seen.Has(name))
                continue
            seen[name] := true
            names.Push(name)
        }
        return names
    }

    static RemoveOldVlcSubtitleSidecars(job, keepPath := "") {
        if !IsObject(job)
            return false

        names := this.VlcSubtitleSidecarCleanupNames(job)
        if (names.Length = 0)
            return false

        DirCreate(AppPaths.VlcSubtitlesDir())
        deleted := false
        keepKey := keepPath != "" ? this.PathKey(keepPath) : ""

        for nameNoExt in names {
            loop files AppPaths.VlcSubtitlesDir() "\" nameNoExt ".typemate-*.*", "F" {
                if (keepKey != "" && this.PathKey(A_LoopFileFullPath) = keepKey)
                    continue
                try {
                    FileDelete(A_LoopFileFullPath)
                    deleted := true
                }
            }

            legacyPattern := AppPaths.VlcSubtitlesDir() "\" nameNoExt ".*"
            loop files legacyPattern, "F" {
                if InStr(A_LoopFileName, ".typemate-")
                    continue
                if (keepKey != "" && this.PathKey(A_LoopFileFullPath) = keepKey)
                    continue
                try {
                    FileDelete(A_LoopFileFullPath)
                    deleted := true
                }
            }
        }

        return deleted
    }

    static SyncSubtitleSidecarForMedia(job, mediaPath, subtitlePath := "", explicitExport := false) {
        if !IsObject(job)
            return ""

        if (subtitlePath = "")
            subtitlePath := this.SubtitlePathForJob(job)
        if (subtitlePath = "" || !FileExist(subtitlePath))
            return ""

        targetPath := this.SidecarSubtitlePathForMedia(mediaPath, subtitlePath)
        if (targetPath = "")
            return ""

        if (this.PathKey(targetPath) = this.PathKey(subtitlePath))
            return FileExist(subtitlePath) ? subtitlePath : ""

        if this.IsInternalSubtitleSidecar(job, targetPath)
            return this.EnsureSubtitleSidecar(subtitlePath, targetPath) ? targetPath : ""

        if !explicitExport
            return ""

        expectedSourceRevision := this.SubtitleFileRevision(subtitlePath)
        if (expectedSourceRevision = "")
            return ""

        ; Ownership belongs to the target path, not to the media variant that led to
        ; it. For example foo.mkv and an exported foo.mp4 both resolve to foo.srt.
        existedBefore := FileExist(targetPath) != ""
        sameBefore := existedBefore && this.FilesHaveSameContent(subtitlePath, targetPath)
        ownedBefore := existedBefore && this.IsSubtitleSidecarOwned(job, targetPath)

        ; Byte-equal user files are safe to use, but are deliberately never adopted:
        ; later updates and cleanup must continue treating them as user-owned.
        if (existedBefore && !ownedBefore)
            return sameBefore ? targetPath : ""
        if (existedBefore && sameBefore)
            return targetPath

        if existedBefore {
            if !this.OverwriteOwnedSubtitleSidecar(job, subtitlePath, targetPath, expectedSourceRevision)
                return ""
            return targetPath
        } else {
            ; CREATE_NEW plus locked-handle commit closes both the exists-check and
            ; post-copy replacement races. A colliding user file remains unowned.
            this.ClearSubtitleSidecarOwnership(job.id, targetPath)
            if this.CreateOwnedSubtitleSidecar(job, subtitlePath, targetPath, expectedSourceRevision)
                return targetPath
            return this.FilesHaveSameContent(subtitlePath, targetPath) ? targetPath : ""
        }
    }

    static SidecarSubtitlePathForMedia(mediaPath, subtitlePath) {
        if (mediaPath = "" || !FileExist(mediaPath))
            return ""

        SplitPath(mediaPath, , &mediaDir, , &mediaNameNoExt)
        if (mediaDir = "" || mediaNameNoExt = "")
            return ""

        SplitPath(subtitlePath, , , &subtitleExt)
        if (subtitleExt = "")
            subtitleExt := "srt"

        return mediaDir "\" mediaNameNoExt "." subtitleExt
    }

    static EnsureSubtitleSidecar(sourcePath, targetPath, expectedSourceRevision := "") {
        if (sourcePath = "" || targetPath = "")
            return false

        SplitPath(targetPath, , &targetDir)
        if (targetDir = "" || !DirExist(targetDir))
            return false

        sourceHandle := this.OpenSubtitleFileHandle(sourcePath, 0x80000000, 0x1)
        if !sourceHandle
            return false

        targetHandle := 0
        try {
            sourceRevision := this.SubtitleFileRevisionFromHandle(sourceHandle)
            if (sourceRevision = ""
                || (expectedSourceRevision != "" && sourceRevision != expectedSourceRevision)) {
                return false
            }

            if (this.PathKey(sourcePath) = this.PathKey(targetPath))
                return true

            if FileExist(targetPath) {
                if (this.SubtitleFileRevision(targetPath) = sourceRevision)
                    return true

                backupPath := targetPath ".typemate.bak"
                if !FileExist(backupPath) {
                    try FileCopy(targetPath, backupPath, false)
                }
            }

            ; Hold the same locked source snapshot through truncation, copy and
            ; verification. CREATE_ALWAYS is safe here because this helper is used
            ; only for TypeMate-internal job/AppData sidecars.
            targetHandle := this.OpenSubtitleFileHandle(targetPath, 0xC0000000, 0x1, 2)
            if !targetHandle
                return false
            if !this.CopySubtitleFileHandles(sourceHandle, targetHandle)
                return false
            return this.SubtitleFileRevisionFromHandle(targetHandle) = sourceRevision
                && this.FileHandlesHaveSameContent(sourceHandle, targetHandle)
        } finally {
            if targetHandle
                DllCall("CloseHandle", "Ptr", targetHandle)
            DllCall("CloseHandle", "Ptr", sourceHandle)
        }
    }

    static FilesHaveSameContent(leftPath, rightPath) {
        if (leftPath = "" || rightPath = "" || !FileExist(leftPath) || !FileExist(rightPath))
            return false

        leftHandle := this.OpenSubtitleFileHandle(leftPath, 0x80000000, 0x1)
        if !leftHandle
            return false
        rightHandle := this.OpenSubtitleFileHandle(rightPath, 0x80000000, 0x1)
        if !rightHandle {
            DllCall("CloseHandle", "Ptr", leftHandle)
            return false
        }

        try return this.FileHandlesHaveSameContent(leftHandle, rightHandle)
        finally {
            DllCall("CloseHandle", "Ptr", rightHandle)
            DllCall("CloseHandle", "Ptr", leftHandle)
        }
    }

    static FileHandlesHaveSameContent(leftHandle, rightHandle) {
        if !leftHandle || !rightHandle
            return false

        newPosition := 0
        if !DllCall("SetFilePointerEx", "Ptr", leftHandle, "Int64", 0, "Int64*", &newPosition, "UInt", 0,
            "Int")
            return false
        if !DllCall("SetFilePointerEx", "Ptr", rightHandle, "Int64", 0, "Int64*", &newPosition, "UInt", 0,
            "Int")
            return false

        leftChunk := Buffer(65536)
        rightChunk := Buffer(65536)
        loop {
            leftRead := 0
            rightRead := 0
            if !DllCall("ReadFile", "Ptr", leftHandle, "Ptr", leftChunk.Ptr, "UInt", leftChunk.Size,
                "UInt*", &leftRead, "Ptr", 0, "Int")
                return false
            if !DllCall("ReadFile", "Ptr", rightHandle, "Ptr", rightChunk.Ptr, "UInt", rightChunk.Size,
                "UInt*", &rightRead, "Ptr", 0, "Int")
                return false
            if (leftRead != rightRead)
                return false
            if (leftRead = 0)
                return true
            if DllCall("msvcrt\memcmp", "Ptr", leftChunk.Ptr, "Ptr", rightChunk.Ptr, "UPtr", leftRead,
                "CDecl Int")
                return false
        }
    }

