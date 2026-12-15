#!/usr/bin/env bash
# Run only on the disposable Linux CI runner. Keep both listeners on loopback.
set -euo pipefail
[[ $GITHUB_ACTIONS == true && $RUNNER_OS == Linux && $(id -u) != 0 ]]
test ! -e /etc/systemd/system/kogg-browser.service
test ! -e /opt/kogg-browser
export fixture="$(mktemp -d "$HOME/.kogg-ci-XXXXXXXX")"
export tester="$(id -un)"
ssh-keygen -q -t ed25519 -N '' -f "$fixture/server"
ssh-keygen -q -t ed25519 -N '' -f "$fixture/client"
export expected="$(ssh-keygen -lf "$fixture/server.pub" | awk '{print $2}')"
sudo mkdir -p /run/sshd
sudo /usr/sbin/sshd -f /dev/null -p 21322 -h "$fixture/server" \
  -o UsePAM=yes -o KbdInteractiveAuthentication=no -E "$fixture/sshd.log" -o ListenAddress=127.0.0.1 -o PidFile="$fixture/sshd.pid" \
  -o AllowUsers="$tester" -o PermitRootLogin=no -o AuthenticationMethods=publickey \
  -o DisableForwarding=yes -o PasswordAuthentication=no -o AuthorizedKeysFile="$fixture/client.pub"
cleanup() {
  sudo grep -Ei 'bad ownership|refused|locked|account|not allowed|failed|invalid|authentication|error:' "$fixture/sshd.log" | cut -c1-145 || true
  sudo systemctl disable --now kogg-browser.service 2>/dev/null || true
  sudo kill "$(sudo cat "$fixture/sshd.pid")" || true
}
trap cleanup EXIT
# Use the extracted MSI service and installer. Test-only bind address.
grep -q 'KOGG_RELAY_BIND=0.0.0.0' lib/relay-provision.mjs
sed -i 's/KOGG_RELAY_BIND=0.0.0.0/KOGG_RELAY_BIND=127.0.0.1/g' lib/relay-provision.mjs
node --input-type=module <<'NODE'
import { createRelayInstaller } from './lib/relay-install.mjs';
import { spawn } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import assert from 'node:assert/strict';
const {fixture,tester,expected}=process.env;
const client=createRelayInstaller(fixture,{
  resolveHost:async()=>({address:'127.0.0.1'}),
  execute(command,args,options) {
    if(command.endsWith('ssh-keyscan.exe'))return spawn('ssh-keyscan',args,options);
    assert.ok(command.endsWith('ssh.exe'));
    return spawn('ssh',['-i',fixture+'/client','-o','IdentitiesOnly=yes',...args],options);
  }
});
const proposal=await client.inspect({host:'relay.kogg.invalid',type:'browser',user:tester,sshPort:21322,port:21443});
assert.equal(proposal.fingerprint,expected);
const reply=await client.install({...proposal,confirm:true,sudo:true});
assert.equal(reply.verified,true);
const saved=JSON.parse(await readFile(fixture+'/relay.json','utf8'));
assert.equal(saved.host,'relay.kogg.invalid');
assert.equal(saved.port,21443);
assert.ok(/^[a-f0-9]{64}$/.test(saved.key));
console.log('PASS Browser relay installed over local SSH and authenticated with generated TLS identity.');
NODE
sudo systemctl is-active --quiet kogg-browser.service
