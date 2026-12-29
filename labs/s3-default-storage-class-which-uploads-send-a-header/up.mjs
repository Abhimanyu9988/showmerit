import { S3Client, PutObjectCommand } from "@aws-sdk/client-s3";
import { Upload } from "@aws-sdk/lib-storage";
const [endpoint, op, cls] = process.argv.slice(2);
const client = new S3Client({ endpoint, forcePathStyle: true, region: "eu-central-1" });
const extra = cls ? { StorageClass: cls } : {};
if (op === "put") await client.send(new PutObjectCommand({ Bucket: "lab", Key: "p", Body: "hello", ...extra }));
if (op === "big") await new Upload({ client, params: { Bucket: "lab", Key: "b", Body: Buffer.alloc(20 * 2 ** 20), ...extra } }).done();
