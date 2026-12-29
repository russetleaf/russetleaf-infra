# The always-on edge of aws.russetleaf.dev (Phase 3 step 1.2; ADRs 3009 and 3010):
# the Route 53 zone delegated and signed from Cloudflare, the ACM certificates, the
# CloudFront distribution on the flat-rate Free plan with origin access control and the
# offline page, the origin secret, the SES identity and the RDS key. The resources are
# split by area: dns.tf, certificates.tf, distribution.tf, secrets.tf, ses.tf, kms.tf.
# The buckets come from module s3-bucket and the web ACL from module waf-web-acl;
# replication to the Backup account is Phase 1 step 2.5's.
