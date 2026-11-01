# License FAQ

Thimlet is licensed under the **GNU General Public License,
version 3 only** (`GPL-3.0-only`). The [license](LICENSE) and [project notice](NOTICE)
control; this page explains the practical meaning.

## What can I do with Thimlet?

You may use it personally, at work, and in a business. You may study, modify,
share, and sell copies. There is no subscription or license fee from this project.
Keep the required copyright and license notices when sharing it.

## Can someone sell a modified version?

Yes. GPL permits charging for original and modified versions. A distributed
derivative must remain under GPLv3, and recipients must receive access to its
complete corresponding source under the license's distribution rules. They
retain the right to modify and redistribute it, including for free. GPL does
not require a seller to contribute changes to this repository.

## Must I publish private changes?

No. Personal changes and changes used only inside your organization do not
generally need to be published. Distribution outside the organization can
trigger source and licensing obligations. Ordinary network use alone is not
the distribution trigger found in GPLv3; this project does not use AGPL.

## Does GPL apply to my files or paid work?

Merely processing files with Thimlet does not put those files under GPL. You
can sell your documents, designs, and other independent work. Incorporating
Thimlet's code into another program is different and can create GPL obligations.

## Where is the corresponding source?

Each [release](https://github.com/WhyLisaWhy/Thimlet/releases) links its exact
Thimlet source commit and downloadable source archive, including build scripts
and configuration. Sparkle is the only bundled third-party runtime dependency:
[Sparkle 2.10.1 source and build files](https://github.com/sparkle-project/Sparkle/tree/2.10.1)
are available as a [ZIP](https://github.com/sparkle-project/Sparkle/archive/refs/tags/2.10.1.zip).
See [build instructions](docs/releasing.md). Building and manually installing
your own version does not require this project's update-signing key or an Apple
Developer ID identity. Forks should use their own update URLs and signing key.

While this repository is private, its source and installers require the same
repository access. Anyone redistributing a binary must also meet GPL's source
availability requirements; a link that recipients cannot access is insufficient.

## What about older previews and third-party code?

The archived 1.1.0 and 1.2.0 previews contain the earlier custom source-available
license and its no-sale restriction. They are preserved as historical releases.
GPL was adopted in the 1.2.1 preview and continues in the 0.9.x preview series.
Current release notes identify the applicable terms.

Sparkle and its bundled components retain their separate permissive licenses.
Their complete notices are in [Sparkle-LICENSE.txt](docs/Sparkle-LICENSE.txt).
Thimlet's GPL does not relicense those independent upstream projects.
