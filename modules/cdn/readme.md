- `modules/cdn` — CloudFront in front of the Elastic Beanstalk API, giving it
  an `https://<id>.cloudfront.net` address (output `api_https_url`) with no
  domain or certificate to manage. Caches nothing; browsers need HTTPS for
  the walker web page's location and camera. CloudFront → EB is still plain
  HTTP until EB gets its own certificate.