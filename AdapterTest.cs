// Smoke test for the published assembly, on a disposable hosted Windows runner.
// Exercise route activation only on an ephemeral GitHub-hosted VM.
using System;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Net.NetworkInformation;
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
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
            // First address the virtual peer in its own /30.
            var read = type.GetMethod("Read", BindingFlags.NonPublic | BindingFlags.Instance);
            bool found = false;
            using (var udp = new UdpClient(new IPEndPoint(IPAddress.Parse("10.234.73.2"),0))) {
                byte[] body = Guid.NewGuid().ToByteArray();
                var target = new IPEndPoint(IPAddress.Parse("10.234.73.1"),22441);
                byte[] buffer = new byte[65536];
                // Startup traffic (e.g. multicast discovery) can precede the test datagram.
                // Drain it until the deadline, sending at most 4 probes per second.
                var started = System.Diagnostics.Stopwatch.StartNew();
                long nextSend = 0;
                int frames = 0, valid = 0;
                while (!found && started.ElapsedMilliseconds < 8000) {
                    if (started.ElapsedMilliseconds >= nextSend) {
                        udp.Send(body,body.Length,target);
                        nextSend = started.ElapsedMilliseconds + 250;
                    }
                    int size = (int)read.Invoke(adapter,new object[]{buffer});
                    frames++;
                    if (size != 0) valid++;
                    found = size == 28+body.Length && buffer[9]==17 && body.SequenceEqual(buffer.Skip(28).Take(body.Length));
                }
                Console.WriteLine("Read calls {0}, valid packets {1}, elapsed {2} ms",frames,valid,started.ElapsedMilliseconds);
            }
            if (!found) throw new Exception("No application UDP payload reached Wintun.");
            Console.WriteLine("PASS Windows app payload reached the tunnel adapter.");
            // Verify the actual temporary IPv4 and IPv6 split routes. Dispose
            // immediately after a local, synchronous lookup. No traffic is forwarded.
            type.GetMethod("ActivateRoutes", BindingFlags.NonPublic | BindingFlags.Instance).Invoke(adapter,null);
            var best = new byte[28];
            best[0] = 2; // sockaddr_in, AF_INET
            best[4] = 1; best[5] = 1; best[6] = 1; best[7] = 1;
            uint index;
            if (GetBestInterfaceEx(best,out index) != 0 || index != ip.GetIPv4Properties().Index)
                throw new Exception("Lower IPv4 route failed.");
            best[4] = 208;
            if (GetBestInterfaceEx(best,out index) != 0 || index != ip.GetIPv4Properties().Index)
                throw new Exception("Upper IPv4 route failed.");
            // Enumerate the four exact routes independently of source selection.
            IntPtr table;
            if(GetIpForwardTable2(0, out table) != 0) throw new Exception("Cannot read the route table.");
            int mask = 0;
            try {
                for(int i=0;i<Marshal.ReadInt32(table);i++) {
                    var row = IntPtr.Add(table,8+i*104);
                    if (Marshal.ReadByte(row,40) != 1) continue;
                    var family = Marshal.ReadInt16(row,12);
                    var id = Marshal.ReadInt32(row,8);
                    if(family==2 && id==ip.GetIPv4Properties().Index)
                        mask |= Marshal.ReadByte(row,16)==0 ? 1 : 2;
                    if(family==23 && id==ip.GetIPv6Properties().Index)
                        mask |= Marshal.ReadByte(row,20)==0 ? 4 : 8;
                }
            } finally { FreeMibTable(table); }
            if(mask!=15) throw new Exception("Missing Windows split routes, observed mask "+mask);
            Console.WriteLine("PASS Windows installed all four split routes on the temporary adapter.");
            using(var socket = new UdpClient(AddressFamily.InterNetworkV6)) {
                socket.Connect(IPAddress.Parse("2606:4700::1111"), 53);
                if (!((IPEndPoint)socket.Client.LocalEndPoint).Address.Equals(IPAddress.Parse("fd73:6b6f:6767::2")))
                    throw new Exception("Windows did not use the tunnel for application IPv6 traffic.");
                Console.WriteLine("PASS Windows selected the tunnel address for an IPv6 UDP socket.");
            }
        }
        Console.WriteLine("PASS Windows selected the tunnel for IPv4 and IPv6 routing.");
        for(int i=0; i<30; i++) {
            if (!NetworkInterface.GetAllNetworkInterfaces().Any(n => n.Name.StartsWith("KOGG Bond "))) {
                Console.WriteLine("PASS Temporary adapter removed.");
                return;
            }
            System.Threading.Thread.Sleep(100);
        }
        throw new Exception("Tunnel interface remained after disposal.");
    }
    [System.Runtime.InteropServices.DllImport("iphlpapi.dll")]
    private static extern uint GetBestInterfaceEx(byte[] dest, out uint index);
    [System.Runtime.InteropServices.DllImport("iphlpapi.dll")]
    private static extern uint GetIpForwardTable2(ushort family, out IntPtr table);
    [DllImport("iphlpapi.dll")]
    private static extern void FreeMibTable(IntPtr table);
}
