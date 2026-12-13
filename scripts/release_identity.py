"""Public release policy. Both values identify the public certificate only."""
import hashlib
from pathlib import Path
import subprocess
import tempfile

SIGNER = 'EF56BF7807157923B496F7ED0C921C0688399E94'
CERT_SHA256 = 'a9d92f97de3f371eec3f3ac69350db6ced13e1049281ed47a0972e7a5c4c78f8'
REQUIREMENT = f'identifier "local.allen.PersonalBoost" and certificate leaf = H"{SIGNER.lower()}"'


def verify_release_identity(app):
    # Check before executing even a command-line probe from the candidate.
    subprocess.run(['codesign', '--verify', '--strict', '--deep', '-R', '=' + REQUIREMENT, app], check=True)
    details = subprocess.check_output(['codesign', '-d', '-r-', app], text=True, stderr=subprocess.STDOUT)
    if 'designated => ' + REQUIREMENT not in details.splitlines():
        raise ValueError('Release identity changed or is tied to a single build')
    with tempfile.TemporaryDirectory() as folder:
        prefix = Path(folder) / 'cert'
        subprocess.run(['codesign', '-d', '--extract-certificates=' + str(prefix), app],
                       check=True, stderr=subprocess.PIPE)
        if hashlib.sha256((Path(folder) / 'cert0').read_bytes()).hexdigest() != CERT_SHA256:
            raise ValueError('Unexpected release certificate')
