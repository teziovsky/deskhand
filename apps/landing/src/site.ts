import { release } from "./release.ts";

/** Everything that changes when Deskhand goes public. `null` means "not public yet" and the page says so or leaves it out. */
export interface Site {
  /** Address of this website, e.g. "https://example.com". */
  siteUrl: string | null;
  /** The public source repository, without a trailing slash. */
  repoUrl: string | null;
  release: {
    version: string;
    downloadUrl: string;
    /** The cask's full name, e.g. "owner/tap/deskhand", or `null` while there is no tap. */
    cask: string | null;
  } | null;
}

const REPO_URL = "https://github.com/teziovsky/deskhand";

const real: Site = {
  siteUrl: "https://deskhand.jakubsoboczynski.pl",
  // Linked from the first release on, together with the download.
  repoUrl: release && REPO_URL,
  release: release && {
    ...release,
    downloadUrl: `${REPO_URL}/releases/download/v${release.version}/Deskhand-${release.version}.zip`,
  },
};

/** What the tests build with LANDING_SAMPLE=1, to see the page as it will be once it is public. */
const sample: Site = {
  siteUrl: "https://deskhand.example",
  repoUrl: "https://github.com/example/deskhand",
  release: {
    version: "1.0.0",
    downloadUrl: "https://github.com/example/deskhand/releases/download/v1.0.0/Deskhand-1.0.0.zip",
    cask: "example/tap/deskhand",
  },
};

export const site: Site = process.env["LANDING_SAMPLE"] === "1" ? sample : real;
