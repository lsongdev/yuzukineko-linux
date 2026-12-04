# Board HTTPS (optional to activate)

The firmware includes a small, static lighttpd server with mbedTLS for port
443. It serves the same `/var/www` files as BusyBox httpd on port 80. HTTP and
SSH work as before. HTTPS starts only after you provision a certificate and
key for this board; no shared private key or CA is baked into the image.

## Provision a certificate

On your computer with OpenSSL 3, set the name or address you intend to put in
the browser. This example uses the board's built-in USB address. If you use
another address, change the IP SAN and the URLs accordingly.

```sh
BOARD_IP=169.254.194.200
work=$(mktemp -d)
umask 077
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -noenc \
  -days 365 -subj '/CN=YuzukiNeko' \
  -addext "subjectAltName=IP:$BOARD_IP" \
  -addext 'basicConstraints=critical,CA:FALSE' \
  -addext 'keyUsage=critical,digitalSignature' \
  -addext 'extendedKeyUsage=serverAuth' \
  -keyout "$work/yuzukineko.key" -out "$work/yuzukineko.pem"
```

Use an already trusted SSH connection to provision the files. Set the root
password over the USB serial console first if SSH has not been configured.

```sh
ssh "root@$BOARD_IP" 'mkdir -p /etc/ssl/certs /etc/ssl/private; umask 077; cat > /etc/ssl/private/yuzukineko.key; chmod 600 /etc/ssl/private/yuzukineko.key' < "$work/yuzukineko.key"
ssh "root@$BOARD_IP" 'cat > /etc/ssl/certs/yuzukineko.pem; chmod 644 /etc/ssl/certs/yuzukineko.pem; /etc/init.d/S96lighttpd start' < "$work/yuzukineko.pem"
curl --cacert "$work/yuzukineko.pem" "https://$BOARD_IP/"
```

Trust only this board's **public certificate** for TLS in your desktop
browser or operating system and verify its fingerprint before importing it.
Never import or share the private key. In Chrome or Edge, open
`https://169.254.194.200/#flash`; the browser must recognize it as secure.
On later boots the HTTPS service starts automatically if the files are
present. For renewal, provision the new pair and stop/start the service.

WebUSB still requires a trusted origin. The existing site and flash flow are unchanged.
