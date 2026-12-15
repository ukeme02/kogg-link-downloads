// Smoke test for the published assembly, on a disposable hosted Windows runner.
// Open and release the temporary interface without changing default routes.
using System;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Net.NetworkInformation;
using System.Net;
using System.Net.Sockets;
class AdapterTest {
    static void Main() {
        if (Environment.GetEnvironmentVariable("GITHUB_ACTIONS") != "true" ||
            Environment.GetEnvironmentVariable("RUNNER_ENVIRONMENT") != "github-hosted")
            throw new InvalidOperationException("Use the disposable GitHub-hosted Windows runner.");
        var type = Assembly.LoadFrom(Path.Combine(AppDomain.CurrentDomain.BaseDirectory,"KoggBond.exe")).GetType("KoggBond.WindowsTunnel",true);
        var open = type.GetMethod("Open", BindingFlags.NonPublic | BindingFlags.Static);
        using (IDisposable adapter = (IDisposable)open.Invoke(null,null)) {
            var nic = NetworkInterface.GetAllNetworkInterfaces().Single(n => n.Name.StartsWith("KOGG Bond "));
            var ip = nic.GetIPProperties();
            if (ip.GetIPv4Properties().Mtu != 1300 || ip.GetIPv6Properties().Mtu != 1300 ||
                !ip.UnicastAddresses.Any(a => a.Address.ToString() == "10.234.73.2") ||
                !ip.UnicastAddresses.Any(a => a.Address.ToString() == "fd73:6b6f:6767::2"))
                throw new InvalidOperationException("Tunnel addresses or MTU were incorrect.");
            Console.WriteLine("PASS Windows loaded Wintun and assigned both tunnel addresses and MTU.");
            // Only address the virtual peer in its own /30. No internet route is installed.
            var read = type.GetMethod("Read", BindingFlags.NonPublic | BindingFlags.Instance);
            bool found = false;
            using (var udp = new UdpClient(new IPEndPoint(IPAddress.Parse("10.234.73.2"),0))) {
                byte[] body = Guid.NewGuid().ToByteArray();
                var target = new IPEndPoint(IPAddress.Parse("10.234.73.1"),22441);
                byte[] buffer = new byte[65536];
                for(int i=0;i<15 && !found;i++) {
                    udp.Send(body,body.Length,target);
                    int size = (int)read.Invoke(adapter,new object[]{buffer});
                    found = size == 28+body.Length && buffer[9]==17 && body.SequenceEqual(buffer.Skip(28).Take(body.Length));
                }
            }
            if (!found) throw new Exception("No application UDP payload reached Wintun.");
            Console.WriteLine("PASS Windows app payload reached the tunnel adapter.");
        }
    }
}
