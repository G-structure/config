import type { OpenNextConfig } from "@opennextjs/aws/types/open-next";

/**
 * OpenNext Configuration (Optional)
 *
 * Only needed if you want to override default OpenNext behavior.
 * Common use cases:
 * - Force ARM64 architecture for better performance/cost
 * - Pin specific sharp version for image optimization
 * - Custom Lambda settings
 *
 * Documentation: https://opennext.js.org/config
 */

const config: OpenNextConfig = {
  default: {
    // Override default server settings
    override: {
      wrapper: "aws-lambda-streaming",
    },
    // Install specific packages and architecture
    install: {
      packages: ["sharp@0.33.5"],
      arch: "arm64", // ARM64 (Graviton) is often cheaper and faster
    },
  },

  // Image optimization function settings
  imageOptimization: {
    install: {
      packages: ["sharp@0.33.5"],
      arch: "arm64",
    },
  },

  // Middleware settings (optional)
  // middleware: {
  //   override: {
  //     wrapper: "aws-lambda-streaming",
  //   },
  // },
};

export default config;
