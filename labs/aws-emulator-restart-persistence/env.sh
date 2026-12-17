# Client settings. Sourced by the other scripts. MODE=emulator talks to AWS Emulator directly with the files it writes
# at each start; MODE=emupersist talks to the proxy on port 4566, where the keys are not checked.
export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_EC2_METADATA_DISABLED=true AWS_DISABLE_HOST_PREFIX_INJECTION=true
if [ "${MODE:-emulator}" = emupersist ]; then
  export AWS_ENDPOINT_URL=http://127.0.0.1:4566 AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test
else
  D=/root/.aws/emulator/9297
  export AWS_ENDPOINT_URL=https://127.0.0.1:9297 AWS_CONFIG_FILE=$D/config
  export AWS_SHARED_CREDENTIALS_FILE=${CREDS:-$D/emulator_credentials} AWS_CA_BUNDLE=${CA:-$D/ca.pem}
fi
BUCKET=orders-files QUEUE=orders TABLE=orders
