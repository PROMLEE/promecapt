#!/usr/bin/env python3
"""Generate llms.txt, the documentation index for LLM and tool readers."""
from pathlib import Path
import argparse

ROOT = Path(__file__).resolve().parent.parent
RAW = 'https://raw.githubusercontent.com/PROMLEE/promecapt/main/'


def sections(version):
    return {
        'Getting started': [
            ('README.md', 'English overview', 'Features, defaults, privacy and installation choices.'),
            ('README.ko.md', '한국어 안내', '한국어 제품 소개와 사용법.'),
            ('README.ja.md', '日本語ガイド', '日本語の機能・インストール・使い方.'),
            ('README.zh-CN.md', '简体中文指南', '功能、安装及使用说明。'),
            ('docs/USAGE.md', 'Usage guide', 'Shortcuts, GIF controls, feature matrix and limits, local storage and privacy.'),
            ('docs/INSTALL.md', 'Install guide', 'Free Apple tools, local ad-hoc build, app installation, permissions, updates and troubleshooting.'),
            ('docs/INSTALL.ko.md', '개발자 계정 없는 설치 가이드', '무료 개발 도구·로컬 빌드·설치·권한·업데이트·문제 해결.'),
        ],
        'Current release': [
            (f'docs/releases/{version}.md', f'{version} release notes', 'Changes in the current release.'),
            ('SECURITY.md', 'Security', 'Local processing, permissions and reporting guidance.'),
            ('LICENSE', 'MIT license', 'Terms for personal and commercial use, modification and redistribution.'),
        ],
        'Development': [
            ('CONTRIBUTING.md', 'Contributing', 'Build checks, translations, Windows prototype, contribution scope and private screen content.'),
            ('docs/RELEASING.md', 'Release workflow', 'Checks, manual Mac acceptance, release steps and signing.'),
            ('CHANGELOG.md', 'Changelog', 'Public release history.'),
        ],
    }


def generated():
    version = (ROOT / '.release-version').read_text().strip()
    parts = ['# Promecapt', '', '> An MIT-licensed, open-source alternative to proprietary macOS screenshot tools: capture, editable annotations, color picking, floating image / GIF pins, region OCR and GIF recording.', '',
             f'Current release: {version}. macOS 13+, Apple Silicon and Intel. Build locally with free Apple command-line tools; no paid Apple Developer account is required. Official packages reuse a persistent self-signed certificate, not an Apple Developer ID or notarization. The initial transition may require a one-time permission refresh. Managed Mac policies still apply.', '',
             'Processing is local. History includes full display snapshots. UI languages: Korean, English, Japanese and Simplified Chinese. OCR recognition: Korean and English. Manual and opt-in automatic updates use signed Sparkle feeds and archives. Version 1.0.0 requires one manual bootstrap installation. GIF frame editing is not implemented.', '']
    for heading, links in sections(version).items():
        parts += ['## ' + heading, '']
        parts += [f'- [{title}]({RAW}{path}): {note}' for path, title, note in links]
        parts.append('')
    return {'llms.txt': '\n'.join(parts)}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--check', action='store_true', help='Fail when generated files are stale')
    args = parser.parse_args()
    for name, content in generated().items():
        file = ROOT / name
        if args.check:
            if not file.exists() or file.read_text() != content:
                raise SystemExit(f'{name} is stale; run python3 scripts/generate-llms.py')
        else:
            file.write_text(content)
    print('LLM documentation is current' if args.check else 'Generated llms.txt')


if __name__ == '__main__':
    main()
