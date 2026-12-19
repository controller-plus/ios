#!/usr/bin/env python3
"""Run the production centre helper and shared vectors without starting a simulator."""
import pathlib,subprocess,sys
root=pathlib.Path(__file__).resolve().parents[1]
work=pathlib.Path(sys.argv[1]).resolve();work.mkdir(parents=True,exist_ok=True)
source=(root/'Sources/RemoteMotion.swift').read_text()
helper=work/'Centre.swift';helper.write_text(source)
main=work/'CentreCheck.swift';main.write_text((root/'tests/remote-centre-macos.swift.fixture').read_text())
subprocess.run(['xcrun','swiftc','-parse-as-library','-module-cache-path',str(work/'cache'),str(helper),str(main),'-o',str(work/'check')],check=True)
subprocess.run([str(work/'check'),str(root/'tests/remote-centre-vectors.json')],check=True)
