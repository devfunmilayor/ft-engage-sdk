using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

namespace FtEngage
{
    public interface IEngageStore
    {
        string Get(string key);
        void Set(string key, string value);
        void Delete(string key);
    }

    public sealed class MemoryStore : IEngageStore
    {
        private readonly Dictionary<string, string> values = new Dictionary<string, string>();

        public string Get(string key) => values.TryGetValue(key, out var value) ? value : null;
        public void Set(string key, string value) => values[key] = value;
        public void Delete(string key) => values.Remove(key);
    }

    /// <summary>One file per key, so the queue survives the app being closed.</summary>
    public sealed class FileStore : IEngageStore
    {
        private readonly string folder;

        public FileStore(string folder)
        {
            this.folder = folder;
            Directory.CreateDirectory(folder);
        }

        private string Path_(string key) => Path.Combine(folder, key);

        public string Get(string key)
        {
            try
            {
                var path = Path_(key);
                if (File.Exists(path)) return File.ReadAllText(path, Encoding.UTF8);
                return File.Exists(path + ".next") ? File.ReadAllText(path + ".next", Encoding.UTF8) : null;
            }
            catch (IOException) { return null; }
            catch (UnauthorizedAccessException) { return null; }
        }

        public void Set(string key, string value)
        {
            var path = Path_(key);
            try
            {
                File.WriteAllText(path + ".next", value, new UTF8Encoding(false));
                if (File.Exists(path)) File.Delete(path);
                File.Move(path + ".next", path);
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }

        public void Delete(string key)
        {
            try
            {
                File.Delete(Path_(key));
                File.Delete(Path_(key) + ".next");
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }
}
