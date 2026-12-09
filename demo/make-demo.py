#!/usr/bin/env python3
"""Writes a made-up company Mac into demo/home, for screenshots and testing without real data.
Every name, path, and result here is invented, except the vendors' published identifiers.

    python3 demo/make-demo.py && THUB_HOME=demo/home thub agents
"""
import json, os, time

HOME = os.path.join(os.path.dirname(os.path.abspath(__file__)), "home")
DATA = os.path.join(HOME, "data")
NOW = int(time.time())

def signer(team, org, ident, es=False, ne=False):
    return {"team_id": team, "org": org, "identifier": ident, "endpoint_security": es, "network_extension": ne, "apple": False}

CS = ("X9E956P446", "CrowdStrike Inc.")
JAMF = ("483DWKW443", "JAMF Software")
OKTA = ("B7F62B65BN", "Okta, Inc.")
ZS = ("PCBCQZJ7S7", "Zscaler Inc.")
OSQ = ("3522FA9PXF", "OSQUERY A Series of LF Projects, LLC")
OSQD = "/opt/osquery/lib/osquery.app/Contents/MacOS/osqueryd"

evidence = {
    "schema_version": 1, "collected_at": NOW, "as_root": True,
    "system_extensions": [
        {"category": "endpoint_security", "enabled": True, "active": True, "team_id": CS[0], "bundle_id": "com.crowdstrike.falcon.Agent", "name": "Falcon Sensor", "state": "[activated enabled]"},
        {"category": "network_extension", "enabled": True, "active": True, "team_id": ZS[0], "bundle_id": "com.zscaler.zscaler.TRPTunnel", "name": "Zscaler Tunnel", "state": "[activated enabled]"},
    ],
    "launch_items": [
        {"label": "com.crowdstrike.falcond", "kind": "daemon", "program": "/Applications/Falcon.app/Contents/Resources/falcond", "signer": signer(*CS, "com.crowdstrike.falcond")},
        {"label": "com.jamf.management.daemon", "kind": "daemon", "program": "/Library/Application Support/JAMF/Jamf.app/Contents/MacOS/Jamf", "signer": signer(*JAMF, "com.jamf.management.daemon")},
        {"label": "com.okta.authentication.service", "kind": "daemon", "program": "/Applications/Okta Verify.app/Contents/XPCServices/OktaAuthenticationService.xpc/Contents/MacOS/OktaAuthenticationService", "signer": signer(*OKTA, "com.okta.authentication.service", es=True)},
        {"label": "com.zscaler.service", "kind": "daemon", "program": "/Applications/Zscaler/Zscaler.app/Contents/PlugIns/ZscalerService", "signer": signer(*ZS, "com.zscaler.service")},
        {"label": "io.osquery.agent", "kind": "daemon", "program": OSQD, "signer": signer(*OSQ, "io.osquery.agent", es=True)},
    ],
    "running": [
        {"path": "/Applications/Okta Verify.app/Contents/XPCServices/OktaAuthenticationService.xpc/Contents/MacOS/OktaAuthenticationService", "user": "root", "pid": 512, "signer": signer(*OKTA, "com.okta.authentication.service", es=True)},
        {"path": OSQD, "user": "root", "pid": 640, "signer": signer(*OSQ, "io.osquery.agent", es=True)},
    ],
    "profiles": [
        {"scope": "_computerlevel", "identifier": "com.example.security.pppc", "name": "Security tools permissions", "organization": "Example Corp",
         "payload_types": ["com.apple.TCC.configuration-profile-policy"], "system_extension_teams": [CS[0], ZS[0]], "content_filters": [],
         "tcc": [{"service": "SystemPolicyAllFiles", "identifier": "com.crowdstrike.falcon.Agent", "identifier_type": "bundleID", "allowed": True},
                 {"service": "SystemPolicyAllFiles", "identifier": OSQD, "identifier_type": "path", "allowed": True},
                 {"service": "SystemPolicyAllFiles", "identifier": "com.jamf.management.daemon", "identifier_type": "bundleID", "allowed": True}]},
        {"scope": "_computerlevel", "identifier": "com.example.mdm", "name": "MDM", "organization": "Example Corp", "payload_types": ["com.apple.mdm"], "tcc": [], "system_extension_teams": [], "content_filters": []},
    ],
    "mdm": {"dep": True, "mdm": True, "user_approved": True, "raw": "", "server": "https://example.jamfcloud.com/mdm/ServerURL"},
    "osquery": [],
    "apps": [],
}

instance = {"id": "demo000001", "pid": 640, "binary": OSQD, "socket": "/var/osquery/osquery.em", "logger_path": "/var/log/osquery",
            "logger_plugin": "filesystem", "config_plugin": "filesystem", "server": "", "manager_path": None, "manager_signer": None,
            "signer": signer(*OSQ, "io.osquery.agent", es=True), "endpoint_security_events": False, "file_events": False,
            "flags": {"config_path": "/var/osquery/osquery.conf", "disable_distributed": "true"}}
evidence["osquery"] = [instance]

schedule = [
    ("disk_encryption", "SELECT name, encrypted FROM disk_encryption;", 3600, [{"name": "/dev/disk3s1", "encrypted": "1"}]),
    ("os_version", "SELECT name, version, build FROM os_version;", 3600, [{"name": "macOS", "version": "26.1", "build": "25B78"}]),
    ("firewall", "SELECT global_state FROM alf;", 3600, [{"global_state": "1"}]),
    ("installed_apps", "SELECT name, bundle_short_version FROM apps;", 86400,
     [{"name": n, "bundle_short_version": v} for n, v in [("Safari", "26.1"), ("Slack", "4.46"), ("Zoom", "6.6"), ("Microsoft Word", "16.102"), ("Visual Studio Code", "1.105")]]),
    ("listening_ports", "SELECT lp.port, p.name FROM listening_ports lp JOIN processes p USING (pid) WHERE lp.port > 0;", 3600,
     [{"port": "631", "name": "cupsd"}, {"port": "5000", "name": "ControlCenter"}, {"port": "7000", "name": "ControlCenter"}]),
    ("usb_devices", "SELECT vendor, model FROM usb_devices;", 86400, [{"vendor": "Apple Inc.", "model": "USB-C Digital AV Multiport Adapter"}]),
]
d = os.path.join(DATA, "osquery", instance["id"])
os.makedirs(d, exist_ok=True)
json.dump(evidence, open(os.path.join(DATA, "evidence.json"), "w"))
json.dump(instance, open(os.path.join(d, "meta.json"), "w"))
json.dump([{"name": f"pack/compliance/{n}", "query": q, "interval": str(i), "executions": str(24 * 7), "last_executed": str(NOW - 600),
            "denylisted": "0", "output_size": "0", "wall_time_ms": "40"} for n, q, i, _ in schedule], open(os.path.join(d, "schedule.json"), "w"))
json.dump(["compliance"], open(os.path.join(d, "packs.json"), "w"))
with open(os.path.join(d, "osqueryd.snapshots.log"), "w") as f:
    for n, q, i, rows in schedule:
        for k in range(3):
            f.write(json.dumps({"name": f"pack/compliance/{n}", "hostIdentifier": "demo-mac", "unixTime": NOW - i * (3 - k), "snapshot": rows, "action": "snapshot"}) + "\n")
open(os.path.join(DATA, "collected_at"), "w").write(str(NOW))

# What the made-up organisation says about its tools, as IT would set in a profile or organisation.json.
organisation = {
    "organisation_name": "Example Corp",
    "contact": "#it-help on Slack",
    "privacy_notice_url": "https://example.com/employee-privacy",
    "tool_notes": {
        "crowdstrike": "Protects against malware and attacks. The security team reviews alerts, not your files or browsing.",
        "jamf": "Keeps macOS up to date, installs work apps, and can lock the Mac if it is lost.",
        "osquery": "Checks that disk encryption, the firewall, and updates are on. Results go to IT once an hour.",
        "okta": "Lets you sign in to work apps without a password, and checks the Mac meets security settings first.",
        "zscaler": "Routes work traffic through our secure network. It is not used to review personal browsing.",
    },
}
json.dump(organisation, open(os.path.join(HOME, "organisation.json"), "w"), indent=2)
print("Demo data written to", HOME)
