export default function Home() {
  return (
    <main className="container">
      <div className="hero">
        <h1>Next.js + SST + OpenNext</h1>
        <p className="subtitle">
          Deployed on AWS with Lambda, CloudFront, and S3
        </p>
      </div>

      <section className="features">
        <div className="feature-card">
          <h2>🚀 Fast</h2>
          <p>
            Global CDN with CloudFront for instant page loads anywhere in the
            world
          </p>
        </div>

        <div className="feature-card">
          <h2>💰 Cost-Effective</h2>
          <p>
            Pay only for what you use with AWS Lambda. No idle servers to
            maintain
          </p>
        </div>

        <div className="feature-card">
          <h2>🔒 Secure</h2>
          <p>
            Integrated with AWS KMS, SOPS, and Ledger hardware wallet for
            secrets
          </p>
        </div>

        <div className="feature-card">
          <h2>📦 Reproducible</h2>
          <p>Fully defined in Nix for consistent builds across all platforms</p>
        </div>
      </section>

      <section className="getting-started">
        <h2>Getting Started</h2>
        <ol>
          <li>
            Enter the SST dev shell: <code>nix develop .#sst</code>
          </li>
          <li>
            Install dependencies: <code>pnpm install</code>
          </li>
          <li>
            Configure AWS: <code>aws configure sso</code>
          </li>
          <li>
            Start dev mode: <code>pnpm sst:dev</code>
          </li>
          <li>
            Deploy to AWS: <code>pnpm sst:deploy</code>
          </li>
        </ol>
      </section>

      <footer>
        <p>
          Built with ❤️ using{" "}
          <a
            href="https://nextjs.org"
            target="_blank"
            rel="noopener noreferrer"
          >
            Next.js
          </a>
          ,{" "}
          <a href="https://sst.dev" target="_blank" rel="noopener noreferrer">
            SST
          </a>
          , and{" "}
          <a
            href="https://opennext.js.org"
            target="_blank"
            rel="noopener noreferrer"
          >
            OpenNext
          </a>
        </p>
      </footer>
    </main>
  );
}
