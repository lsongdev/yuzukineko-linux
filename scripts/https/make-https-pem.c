/* Generate a unique private key and self-signed leaf for the USB address. */
#include <stdio.h>
#include <stdlib.h>

#include <mbedtls/ctr_drbg.h>
#include <mbedtls/ecp.h>
#include <mbedtls/entropy.h>
#include <mbedtls/oid.h>
#include <mbedtls/pk.h>
#include <mbedtls/platform_util.h>
#include <mbedtls/x509_crt.h>

int main(void)
{
    mbedtls_entropy_context entropy;
    mbedtls_ctr_drbg_context random;
    mbedtls_pk_context key;
    mbedtls_x509write_cert cert;
    unsigned char serial[16], key_pem[1024], cert_pem[2048];
    const unsigned char label[] = "yuzukineko-https";
    const char name[] = "CN=YuzukiNeko";
    /* DER GeneralNames: one iPAddress, 169.254.194.200 (not a DNS name). */
    const unsigned char san[] = {0x30, 6, 0x87, 4, 169, 254, 194, 200};
    /* DER ExtendedKeyUsage: id-kp-serverAuth only. */
    const unsigned char server_auth[] = {
        0x30, 10, 0x06, 8, 0x2b, 6, 1, 5, 5, 7, 3, 1
    };
    int rc;
    int status = EXIT_FAILURE;

    mbedtls_entropy_init(&entropy);
    mbedtls_ctr_drbg_init(&random);
    mbedtls_pk_init(&key);
    mbedtls_x509write_crt_init(&cert);
#define CHECK(op) do { if ((rc = (op)) != 0) goto done; } while (0)
    CHECK(mbedtls_ctr_drbg_seed(&random, mbedtls_entropy_func, &entropy,
                                label, sizeof(label) - 1));
    CHECK(mbedtls_pk_setup(&key, mbedtls_pk_info_from_type(MBEDTLS_PK_ECKEY)));
    CHECK(mbedtls_ecp_gen_key(MBEDTLS_ECP_DP_SECP256R1, mbedtls_pk_ec(key),
                              mbedtls_ctr_drbg_random, &random));
    CHECK(mbedtls_ctr_drbg_random(&random, serial, sizeof(serial)));
    serial[0] = (unsigned char)((serial[0] & 0x7f) | 1);
    mbedtls_x509write_crt_set_version(&cert, MBEDTLS_X509_CRT_VERSION_3);
    mbedtls_x509write_crt_set_md_alg(&cert, MBEDTLS_MD_SHA256);
    mbedtls_x509write_crt_set_subject_key(&cert, &key);
    mbedtls_x509write_crt_set_issuer_key(&cert, &key);
    CHECK(mbedtls_x509write_crt_set_serial_raw(&cert, serial, sizeof(serial)));
    CHECK(mbedtls_x509write_crt_set_subject_name(&cert, name));
    CHECK(mbedtls_x509write_crt_set_issuer_name(&cert, name));
    /* This board has no reliable RTC at boot. The client validates dates. */
    CHECK(mbedtls_x509write_crt_set_validity(&cert, "20200101000000", "20371231235959"));
    CHECK(mbedtls_x509write_crt_set_basic_constraints(&cert, 0, -1));
    CHECK(mbedtls_x509write_crt_set_key_usage(&cert, MBEDTLS_X509_KU_DIGITAL_SIGNATURE));
    CHECK(mbedtls_x509write_crt_set_extension(&cert, MBEDTLS_OID_SUBJECT_ALT_NAME,
          MBEDTLS_OID_SIZE(MBEDTLS_OID_SUBJECT_ALT_NAME), 0, san, sizeof(san)));
    CHECK(mbedtls_x509write_crt_set_extension(&cert, MBEDTLS_OID_EXTENDED_KEY_USAGE,
          MBEDTLS_OID_SIZE(MBEDTLS_OID_EXTENDED_KEY_USAGE), 0, server_auth, sizeof(server_auth)));
    CHECK(mbedtls_x509write_crt_pem(&cert, cert_pem, sizeof(cert_pem),
                                   mbedtls_ctr_drbg_random, &random));
    CHECK(mbedtls_pk_write_key_pem(&key, key_pem, sizeof(key_pem)));
    if (fputs((char *)cert_pem, stdout) == EOF ||
        fputs((char *)key_pem, stdout) == EOF || fflush(stdout) == EOF) {
        perror("writing HTTPS identity");
        goto done;
    }
    status = EXIT_SUCCESS;
done:
    if (rc != 0)
        fprintf(stderr, "Generating HTTPS certificate failed: -0x%04x\n", (unsigned int)-rc);
    mbedtls_platform_zeroize(key_pem, sizeof(key_pem));
    mbedtls_x509write_crt_free(&cert);
    mbedtls_pk_free(&key);
    mbedtls_ctr_drbg_free(&random);
    mbedtls_entropy_free(&entropy);
    return status;
}
