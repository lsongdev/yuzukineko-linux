# Board HTTPS

The firmware serves the built-in page at
`https://169.254.194.200/` on port 443. On the first normal boot, it
generates a per-board P-256 key and a self-signed certificate. The certificate
has one IP subject alternative name, `169.254.194.200`; the DHCP address
is not part of the identity. Nothing private is shipped in the image.

The identity is stored at `/etc/ssl/private/yuzukineko.pem` (root only).
It is reused across reboots as long as the writable overlay is preserved.
Erasing the overlay creates a new identity. Certificate dates do not
depend on the board's clock. HTTP and SSH are unchanged.

## Trust this board on your computer

The first HTTPS connection can show a trust warning. The browser must trust
this board's certificate for it to treat the page as a secure origin. Use a
trusted channel such as the USB serial console to export just the public
certificate:

```sh
sed -n '/^-----BEGIN CERTIFICATE-----$/,/^-----END CERTIFICATE-----$/p' \
    /etc/ssl/private/yuzukineko.pem
```

Save that output as a PEM certificate and trust that certificate individually
for TLS in your browser or operating system. **Do not copy/import the full
PEM file:** it also contains the board's private key. You can also verify the
address and the certificate from your computer:

```sh
openssl x509 -in yuzukineko-public.pem -noout -fingerprint -sha256 -ext subjectAltName
curl --cacert yuzukineko-public.pem https://169.254.194.200/
```
