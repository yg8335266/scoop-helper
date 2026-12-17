using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace ScoopHelper
{
    public class AppItem
    {
        public string Name { get; set; }
        public string Version { get; set; }
        public string Source { get; set; }
        public string Updated { get; set; }
        public string Info { get; set; }
        public string StatusText { get; set; }
        public string LatestVersion { get; set; }
        public bool IsHeld { get; set; }
        public bool HasUpdate { get; set; }
    }

    public class BucketItem
    {
        public string Name { get; set; }
        public string Source { get; set; }
        public string Updated { get; set; }
        public string Manifests { get; set; }
    }

    public class SearchItem
    {
        public string Name { get; set; }
        public string Version { get; set; }
        public string Bucket { get; set; }
        public string Info { get; set; }
        public string FullName { get { return string.IsNullOrEmpty(Bucket) ? Name : Bucket + "/" + Name; } }
    }

    public class StatusItem
    {
        public string Name { get; set; }
        public string Installed { get; set; }
        public string Latest { get; set; }
        public string MissingDeps { get; set; }
        public string Info { get; set; }
    }

    public class ExecResult
    {
        public int Code { get; set; }
        public string Stdout { get; set; }
        public string Stderr { get; set; }
    }

    public static class ScoopRunner
    {
        private static readonly Regex AnsiRegex = new Regex(@"\x1B\[[0-9;]*[A-Za-z]", RegexOptions.Compiled);

        private static string PsQuote(string arg)
        {
            return "'" + (arg ?? "").Replace("'", "''") + "'";
        }

        public static string FormatCommand(string[] args)
        {
            return "scoop " + string.Join(" ", args.Select(a => a.Contains(" ") ? "\"" + a + "\"" : a));
        }

        private static string BuildPsCommand(string[] args)
        {
            var quoted = string.Join(" ", args.Select(PsQuote));
            return "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; " +
                   "$OutputEncoding = [System.Text.Encoding]::UTF8; " +
                   "$env:NO_COLOR = '1'; " +
                   "scoop " + quoted;
        }

        private static ProcessStartInfo CreatePsStartInfo(string[] args)
        {
            var psi = new ProcessStartInfo
            {
                FileName = "powershell.exe",
                Arguments = "-NoProfile -ExecutionPolicy Bypass -Command \"" + BuildPsCommand(args).Replace("\"", "\\\"") + "\"",
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8
            };
            psi.EnvironmentVariables["NO_COLOR"] = "1";
            return psi;
        }

        private static string FindScoopSearchExe()
        {
            var pathEnv = Environment.GetEnvironmentVariable("PATH") ?? "";
            foreach (var dir in pathEnv.Split(new[] { ';' }, StringSplitOptions.RemoveEmptyEntries))
            {
                try
                {
                    var p = System.IO.Path.Combine(dir.Trim(), "scoop-search.exe");
                    if (System.IO.File.Exists(p)) return p;
                }
                catch { }
            }
            return null;
        }

        public static Task<ExecResult> SearchAsync(string query, bool useFast = true)
        {
            var fastExe = useFast ? FindScoopSearchExe() : null;
            if (string.IsNullOrEmpty(fastExe))
                return ExecAsync("search", query);

            return Task.Run(() =>
            {
                try
                {
                    var psi = new ProcessStartInfo
                    {
                        FileName = fastExe,
                        Arguments = "\"" + (query ?? "").Replace("\"", "") + "\"",
                        UseShellExecute = false,
                        CreateNoWindow = true,
                        RedirectStandardOutput = true,
                        RedirectStandardError = true,
                        StandardOutputEncoding = Encoding.UTF8,
                        StandardErrorEncoding = Encoding.UTF8
                    };
                    using (var proc = Process.Start(psi))
                    {
                        var outTask = proc.StandardOutput.ReadToEndAsync();
                        var errTask = proc.StandardError.ReadToEndAsync();
                        proc.WaitForExit();
                        return new ExecResult
                        {
                            Code = proc.ExitCode,
                            Stdout = AnsiRegex.Replace(outTask.Result ?? "", ""),
                            Stderr = AnsiRegex.Replace(errTask.Result ?? "", "")
                        };
                    }
                }
                catch
                {
                    return ExecAsync("search", query).Result;
                }
            });
        }

        public static Task<ExecResult> ExecAsync(params string[] args)
        {
            return Task.Run(() =>
            {
                using (var proc = Process.Start(CreatePsStartInfo(args)))
                {
                    var outTask = proc.StandardOutput.ReadToEndAsync();
                    var errTask = proc.StandardError.ReadToEndAsync();
                    proc.WaitForExit();
                    return new ExecResult
                    {
                        Code = proc.ExitCode,
                        Stdout = AnsiRegex.Replace(outTask.Result ?? "", ""),
                        Stderr = AnsiRegex.Replace(errTask.Result ?? "", "")
                    };
                }
            });
        }

        private static string _cachedCacheDir;

        public static string GetCacheDir()
        {
            if (!string.IsNullOrEmpty(_cachedCacheDir) && System.IO.Directory.Exists(_cachedCacheDir))
                return _cachedCacheDir;

            var envCache = Environment.GetEnvironmentVariable("SCOOP_CACHE");
            if (!string.IsNullOrEmpty(envCache) && System.IO.Directory.Exists(envCache))
                return (_cachedCacheDir = envCache);

            var envScoop = Environment.GetEnvironmentVariable("SCOOP");
            if (!string.IsNullOrEmpty(envScoop))
            {
                var p = System.IO.Path.Combine(envScoop, "cache");
                if (System.IO.Directory.Exists(p)) return (_cachedCacheDir = p);
            }

            var fastExe = FindScoopSearchExe();
            if (!string.IsNullOrEmpty(fastExe))
            {
                // e.g. C:\Software\Scoop\root\shims\scoop-search.exe -> ..\cache
                try
                {
                    var root = System.IO.Path.GetFullPath(System.IO.Path.Combine(System.IO.Path.GetDirectoryName(fastExe), "..", "cache"));
                    if (System.IO.Directory.Exists(root)) return (_cachedCacheDir = root);
                }
                catch { }
            }

            var userCache = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "scoop", "cache");
            if (System.IO.Directory.Exists(userCache)) return (_cachedCacheDir = userCache);
            return null;
        }

        public static long ParseSizeBytes(string sizeText)
        {
            var m = Regex.Match(sizeText ?? "", @"([\d.]+)\s*([KMGT]?B)", RegexOptions.IgnoreCase);
            if (!m.Success) return 0;
            double val;
            if (!double.TryParse(m.Groups[1].Value, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out val))
                return 0;
            switch (m.Groups[2].Value.ToUpperInvariant())
            {
                case "KB": return (long)(val * 1024);
                case "MB": return (long)(val * 1024 * 1024);
                case "GB": return (long)(val * 1024 * 1024 * 1024);
                case "TB": return (long)(val * 1024L * 1024 * 1024 * 1024);
                default: return (long)val;
            }
        }

        public static string FormatBytes(long bytes)
        {
            if (bytes >= 1024L * 1024 * 1024) return (bytes / (1024.0 * 1024 * 1024)).ToString("0.00") + " GB";
            if (bytes >= 1024 * 1024) return (bytes / (1024.0 * 1024)).ToString("0.0") + " MB";
            if (bytes >= 1024) return (bytes / 1024.0).ToString("0.0") + " KB";
            return bytes + " B";
        }

        public static Process RunStreamAsync(string[] args, Action<string, bool> onOutput, Action<int> onDone)
        {
            var psi = CreatePsStartInfo(args);
            psi.RedirectStandardInput = true;
            var proc = new Process { StartInfo = psi };

            Task.Run(() =>
            {
                try
                {
                    proc.Start();

                    Action<System.IO.StreamReader> pump = reader =>
                    {
                        var sb = new StringBuilder();
                        bool replaceNext = false;
                        var buf = new char[256];
                        int n;
                        while ((n = reader.Read(buf, 0, buf.Length)) > 0)
                        {
                            for (int i = 0; i < n; i++)
                            {
                                char c = buf[i];
                                if (c == '\r')
                                {
                                    if (sb.Length > 0)
                                    {
                                        onOutput(AnsiRegex.Replace(sb.ToString(), ""), replaceNext);
                                        sb.Clear();
                                        replaceNext = true;
                                    }
                                    else
                                    {
                                        replaceNext = true;
                                    }
                                }
                                else if (c == '\n')
                                {
                                    onOutput(AnsiRegex.Replace(sb.ToString(), ""), replaceNext);
                                    sb.Clear();
                                    replaceNext = false;
                                }
                                else
                                {
                                    sb.Append(c);
                                }
                            }
                            if (sb.Length > 0 && replaceNext)
                            {
                                onOutput(AnsiRegex.Replace(sb.ToString(), ""), true);
                                sb.Clear();
                            }
                        }
                        if (sb.Length > 0)
                            onOutput(AnsiRegex.Replace(sb.ToString(), ""), replaceNext);
                    };

                    var tOut = Task.Run(() => pump(proc.StandardOutput));
                    var tErr = Task.Run(() => pump(proc.StandardError));
                    Task.WaitAll(tOut, tErr);
                    proc.WaitForExit();
                    onDone(proc.ExitCode);
                }
                catch (Exception ex)
                {
                    onOutput("[执行出错] " + ex.Message, false);
                    onDone(1);
                }
                finally
                {
                    try { proc.Dispose(); } catch { }
                }
            });
            return proc;
        }

        public static List<AppItem> ParseApps(string text)
        {
            var list = new List<AppItem>();
            bool inTable = false;
            foreach (var line in (text ?? "").Split(new[] { "\r\n", "\n" }, StringSplitOptions.None))
            {
                var trimmed = line.Trim();
                if (string.IsNullOrEmpty(trimmed)) continue;
                if (Regex.IsMatch(trimmed, @"^----\s+-------"))
                {
                    inTable = true;
                    continue;
                }
                if (!inTable) continue;
                var m = Regex.Match(line, @"^(\S+)\s+(\S+)\s+(\S+)\s+(\d{4}-\d{2}-\d{2}\s+\d{2}:\d{2}:\d{2})\s*(.*)$");
                if (m.Success)
                {
                    var info = (m.Groups[5].Value ?? "").Trim();
                    bool held = Regex.IsMatch(info, @"held", RegexOptions.IgnoreCase);
                    list.Add(new AppItem
                    {
                        Name = m.Groups[1].Value,
                        Version = m.Groups[2].Value,
                        Source = m.Groups[3].Value,
                        Updated = m.Groups[4].Value,
                        Info = info,
                        IsHeld = held,
                        StatusText = held ? "已锁定" : (string.IsNullOrEmpty(info) ? "正常" : info)
                    });
                }
            }
            return list;
        }

        public static List<BucketItem> ParseBuckets(string text)
        {
            var tableList = new List<BucketItem>();
            bool inTable = false;
            foreach (var line in (text ?? "").Split(new[] { "\r\n", "\n" }, StringSplitOptions.None))
            {
                var trimmed = line.Trim();
                if (string.IsNullOrEmpty(trimmed)) continue;
                if (Regex.IsMatch(trimmed, @"^----\s+------"))
                {
                    inTable = true;
                    continue;
                }
                if (inTable)
                {
                    var m = Regex.Match(trimmed, @"^(\S+)\s+(\S+)\s+(\d{4}[\/-]\d{1,2}[\/-]\d{1,2}\s+\d{1,2}:\d{2}:\d{2})\s+(\d+)");
                    if (m.Success)
                    {
                        tableList.Add(new BucketItem
                        {
                            Name = m.Groups[1].Value,
                            Source = m.Groups[2].Value,
                            Updated = m.Groups[3].Value,
                            Manifests = m.Groups[4].Value
                        });
                    }
                    else
                    {
                        var parts = Regex.Split(trimmed, @"\s{2,}");
                        if (parts.Length >= 2)
                        {
                            tableList.Add(new BucketItem
                            {
                                Name = parts[0],
                                Source = parts.Length > 1 ? parts[1] : "",
                                Updated = parts.Length > 2 ? parts[2] : "",
                                Manifests = parts.Length > 3 ? parts[3] : ""
                            });
                        }
                    }
                }
            }
            if (tableList.Count > 0) return tableList;

            // Fallback Format-List
            var blocks = Regex.Split((text ?? "").Trim(), @"\r?\n\s*\r?\n");
            var list = new List<BucketItem>();
            foreach (var block in blocks)
            {
                var b = new BucketItem();
                foreach (var line in block.Split(new[] { "\r\n", "\n" }, StringSplitOptions.None))
                {
                    var idx = line.IndexOf(':');
                    if (idx < 0) continue;
                    var key = line.Substring(0, idx).Trim().ToLowerInvariant();
                    var val = line.Substring(idx + 1).Trim();
                    if (key == "name") b.Name = val;
                    else if (key == "source") b.Source = val;
                    else if (key == "updated") b.Updated = val;
                    else if (key == "manifests") b.Manifests = val;
                }
                if (!string.IsNullOrEmpty(b.Name)) list.Add(b);
            }
            return list;
        }

        public static List<StatusItem> ParseStatus(string text)
        {
            var items = new List<StatusItem>();
            bool inTable = false;
            foreach (var line in (text ?? "").Split(new[] { "\r\n", "\n" }, StringSplitOptions.None))
            {
                var trimmed = line.Trim();
                if (string.IsNullOrEmpty(trimmed)) continue;
                if (Regex.IsMatch(trimmed, @"^----\s+"))
                {
                    inTable = true;
                    continue;
                }
                if (!inTable) continue;
                var m = Regex.Match(trimmed, @"^(\S+)\s+(\S+)\s+(\S+)(?:\s+(.*))?$");
                if (m.Success)
                {
                    items.Add(new StatusItem
                    {
                        Name = m.Groups[1].Value,
                        Installed = m.Groups[2].Value,
                        Latest = m.Groups[3].Value,
                        Info = (m.Groups[4].Value ?? "").Trim()
                    });
                }
            }
            return items;
        }

        public static List<SearchItem> ParseSearch(string text)
        {
            var results = new List<SearchItem>();
            string currentBucket = "";
            bool inTable = false;
            foreach (var line in (text ?? "").Split(new[] { "\r\n", "\n" }, StringSplitOptions.None))
            {
                var trimmed = line.Trim();
                if (string.IsNullOrEmpty(trimmed)) continue;
                var bh = Regex.Match(trimmed, @"^'([^']+)'\s+bucket:$", RegexOptions.IgnoreCase);
                if (bh.Success)
                {
                    currentBucket = bh.Groups[1].Value;
                    inTable = false;
                    continue;
                }
                if (Regex.IsMatch(trimmed, @"^----\s+"))
                {
                    inTable = true;
                    continue;
                }
                var ss = Regex.Match(trimmed, @"^(\S+)\s+\(([^)]+)\)(?:\s+-->\s+(.*))?$");
                if (ss.Success && !string.IsNullOrEmpty(currentBucket))
                {
                    results.Add(new SearchItem
                    {
                        Name = ss.Groups[1].Value,
                        Version = ss.Groups[2].Value,
                        Bucket = currentBucket,
                        Info = (ss.Groups[3].Value ?? "").Trim()
                    });
                    continue;
                }
                if (inTable)
                {
                    var parts = Regex.Split(trimmed, @"\s{2,}");
                    if (parts.Length >= 3)
                    {
                        results.Add(new SearchItem
                        {
                            Name = parts[0],
                            Version = parts[1],
                            Bucket = parts[2],
                            Info = parts.Length > 3 ? string.Join(" ", parts.Skip(3)) : ""
                        });
                    }
                }
            }
            return results;
        }
    }
}
