#!/bin/sh
# Pravi samopotpisani sertifikat "Precica Local" u login keychainu, samo za
# potpisivanje ove aplikacije na ovom Macu. Sa istim potpisom macOS pamti
# dozvole i posle nove verzije. Ispisuje ime sertifikata, ili "-" ako ne uspe.
set -u
name="Precica Local"
keychain="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$name" "$keychain" >/dev/null 2>&1; then
    echo "$name"; exit 0
fi
work="$(mktemp -d)" || { echo "-"; exit 0; }
trap 'rm -rf "$work"' EXIT
cat > "$work/c.cnf" <<'C'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = Precica Local
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
C
password="$(uuidgen)"
# Sistemski openssl: p12 iz novijih verzija keychain ne ume da pročita.
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$work/c.cnf" \
    -keyout "$work/k.pem" -out "$work/c.pem" >/dev/null 2>&1 &&
/usr/bin/openssl pkcs12 -export -inkey "$work/k.pem" -in "$work/c.pem" -name "$name" \
    -out "$work/c.p12" -passout "pass:$password" >/dev/null 2>&1 &&
security import "$work/c.p12" -k "$keychain" -P "$password" -T /usr/bin/codesign >/dev/null 2>&1 &&
{ echo "$name"; exit 0; }
echo "-"
