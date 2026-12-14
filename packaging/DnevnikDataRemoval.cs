using System;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class DnevnikDataRemoval
{
    const uint ReadAttributes = 0x80;
    const uint DeleteAccess = 0x10000;
    const uint ReadOnlyAttribute = 0x1;
    const uint DirectoryAttribute = 0x10;
    const uint ReparseAttribute = 0x400;
    const uint OpenReparsePoint = 0x00200000;
    const uint BackupSemantics = 0x02000000;
    const int FileDispositionInfo = 4;
    const int FileAttributeTagInfo = 9;
    const int FileDispositionInfoEx = 21;
    const uint DispositionDelete = 0x1;
    const uint DispositionPosix = 0x2;
    const uint DispositionIgnoreReadOnly = 0x10;

    [StructLayout(LayoutKind.Sequential)]
    struct AttributeTag
    {
        public uint Attributes;
        public uint Tag;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern SafeFileHandle CreateFile(string path, uint access, FileShare share,
        IntPtr security, FileMode mode, uint flags, IntPtr template);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetFileInformationByHandleEx(SafeFileHandle file, int infoClass,
        out AttributeTag info, uint size);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetFileInformationByHandle(SafeFileHandle file, int infoClass,
        ref byte delete, uint size);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool SetFileInformationByHandle(SafeFileHandle file, int infoClass,
        ref uint flags, uint size);

    static SafeFileHandle Open(string path, uint access)
    {
        // Keep each directory open without write or delete sharing while walking it.
        // Open the link itself if the last path component is a reparse point.
        SafeFileHandle handle = CreateFile(@"\\?\" + path, access, FileShare.Read,
            IntPtr.Zero, FileMode.Open, OpenReparsePoint | BackupSemantics, IntPtr.Zero);
        if (!handle.IsInvalid)
            return handle;
        int error = Marshal.GetLastWin32Error();
        handle.Dispose();
        if (error == 2 || error == 3)
            return null;
        throw new IOException(path, new Win32Exception(error));
    }

    static uint Attributes(SafeFileHandle handle, string path)
    {
        AttributeTag info;
        if (!GetFileInformationByHandleEx(handle, FileAttributeTagInfo, out info, 8))
            throw new IOException(path, new Win32Exception(Marshal.GetLastWin32Error()));
        if ((info.Attributes & ReparseAttribute) != 0)
            throw new IOException("Redirected or linked path: " + path);
        return info.Attributes;
    }

    public static void Remove(string path)
    {
        string fullPath = Path.GetFullPath(path);
        string root = Path.GetPathRoot(fullPath);
        if (String.IsNullOrEmpty(root) || root.Length != 3 || root[1] != ':' ||
            new DriveInfo(root).DriveType != DriveType.Fixed || fullPath.Length == root.Length)
            throw new IOException("Expected a folder on a local drive: " + path);
        string[] parts = fullPath.Substring(root.Length).Split(Path.DirectorySeparatorChar);
        RemoveFrom(root, parts, 0);
    }

    static void RemoveFrom(string parent, string[] parts, int index)
    {
        string path = Path.Combine(parent, parts[index]);
        if (index == parts.Length - 1)
        {
            RemoveEntry(path, true);
            return;
        }

        using (SafeFileHandle folder = Open(path, ReadAttributes))
        {
            if (folder == null)
                return;
            if ((Attributes(folder, path) & DirectoryAttribute) == 0)
                throw new IOException("Expected a directory: " + path);
            RemoveFrom(path, parts, index + 1);
        }
    }

    static void RemoveEntry(string path, bool requireDirectory)
    {
        using (SafeFileHandle entry = Open(path, ReadAttributes | DeleteAccess))
        {
            if (entry == null)
                return;
            uint attributes = Attributes(entry, path);
            bool isDirectory = (attributes & DirectoryAttribute) != 0;
            if (requireDirectory && !isDirectory)
                throw new IOException("Expected a directory: " + path);
            if (isDirectory)
            {
                foreach (string child in Directory.GetFileSystemEntries(path))
                    RemoveEntry(child, false);
            }

            bool marked;
            if ((attributes & ReadOnlyAttribute) != 0)
            {
                uint flags = DispositionDelete | DispositionPosix | DispositionIgnoreReadOnly;
                marked = SetFileInformationByHandle(entry, FileDispositionInfoEx, ref flags, sizeof(uint));
            }
            else
            {
                byte delete = 1;
                marked = SetFileInformationByHandle(entry, FileDispositionInfo, ref delete, sizeof(byte));
            }
            if (!marked)
                throw new IOException(path, new Win32Exception(Marshal.GetLastWin32Error()));
        }
    }
}
