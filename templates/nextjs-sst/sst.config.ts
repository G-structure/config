/// <reference path="./.sst/platform/config.d.ts" />

/**
 * SST Configuration for Next.js deployment on AWS
 *
 * This configuration deploys your Next.js app using OpenNext under the hood.
 * OpenNext converts Next.js apps to run on AWS Lambda and CloudFront.
 *
 * Documentation:
 * - SST Nextjs: https://sst.dev/docs/component/aws/nextjs
 * - OpenNext: https://opennext.js.org/
 */

export default $config({
  app(input) {
    return {
      name: "my-nextjs-app",
      removal: input?.stage === "production" ? "retain" : "remove",
      home: "aws",
      providers: {
        aws: {
          region: "us-west-2", // Change to your preferred region
        },
      },
    };
  },
  async run() {
    // Deploy the Next.js app found in ./app
    const web = new sst.aws.Nextjs("WebApp", {
      path: "app",

      // Domain configuration (optional)
      // Uncomment and configure if you have a domain in Route 53
      // domain: {
      //   name: "example.com",
      //   redirects: ["www.example.com"],
      // },

      // Environment variables for your Next.js app
      environment: {
        NEXT_PUBLIC_APP_NAME: "My Next.js App",
        NEXT_PUBLIC_STAGE: $app.stage,
      },

      // OpenNext build configuration (optional)
      // buildCommand: "pnpm build",

      // CloudFront configuration (optional)
      // invalidation: {
      //   wait: true,
      //   paths: ["/*"],
      // },

      // Lambda configuration (optional)
      // server: {
      //   memory: "1024 MB",
      //   timeout: "30 seconds",
      // },
    });

    // Example: Add an S3 bucket and link it to your app
    // const bucket = new sst.aws.Bucket("Uploads");
    // web.link([bucket]);

    // Example: Add a database
    // const database = new sst.aws.Postgres("Database", {
    //   vpc: { ... }
    // });
    // web.link([database]);

    return {
      url: web.url,
      // domain: web.domain?.name,
    };
  },
});
