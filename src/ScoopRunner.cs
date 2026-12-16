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

        public static Process RunStreamAsync(string[] args, Action<string> onLine, Action<int> onDone)
        {
            var psi = CreatePsStartInfo(args);
            psi.RedirectStandardInput = true;
            var proc = new Process { StartInfo = psi };

            Task.Run(() =>
            {
                try
                {
                    proc.OutputDataReceived += (s, e) =>
                    {
                        if (e.Data != null) onLine(AnsiRegex.Replace(e.Data, ""));
                    };
                    proc.ErrorDataReceived += (s, e) =>
                    {
                        if (e.Data != null) onLine(AnsiRegex.Replace(e.Data, ""));
                    };
                    proc.Start();
                    proc.BeginOutputReadLine();
                    proc.BeginErrorReadLine();
                    proc.WaitForExit();
                    onDone(proc.ExitCode);
                }
                catch (Exception ex)
                {
                    onLine("[执行出错] " + ex.Message);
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
                var parts = Regex.Split(trimmed, @"\s{2,}");
                if (parts.Length >= 2)
                {
                    items.Add(new StatusItem
                    {
                        Name = parts[0],
                        Installed = parts.Length > 1 ? parts[1] : "",
                        Latest = parts.Length > 2 ? parts[2] : "",
                        MissingDeps = parts.Length > 3 ? parts[3] : "",
                        Info = parts.Length > 4 ? string.Join(" ", parts.Skip(4)) : ""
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
