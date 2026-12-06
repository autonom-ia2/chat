#!/usr/bin/env python3
"""Num PR que não toca em nada que o Vitest lê, diz para pular o Vitest (#3422).

Só o evento pull_request passa por aqui: a fila de merge roda o Vitest sempre. Na dúvida (lista vazia, arquivo de
tela, configuração do build, ou arquivo que algum código JS cita pelo caminho) devolve "true" e o Vitest roda.

O código JS lê alguns arquivos de fora da tela pelo caminho relativo (config/markdown_embeds.yml,
config/initializers/languages.rb?raw, spec/fixtures/*.json, lib/operator_guide/*.json): o import traz o caminho a
partir da raiz, então basta procurar o caminho do arquivo alterado no código JS.

Uso: vitest_escopo.py --alterados alterados.txt [--raiz .]
Imprime "true" (roda o Vitest) ou "false" (pula).
"""
import argparse
import sys
from pathlib import Path

# Pastas que o Vitest testa, que entram no build ou que os testes de scripts/ leem de verdade (traduções do servidor em
# scripts/i18n-pacotes, Guia e Central de Ajuda): tudo aqui roda o Vitest.
PASTAS_DA_TELA = ('app/javascript/', 'scripts/', 'theme/', 'public/', 'lib/operator_guide/', 'lib/central_de_ajuda/',
                  'docs/central-de-ajuda/', 'config/locales/')
# Configuração do Vitest, do Vite e das dependências JS.
CONFIG_DA_TELA = ('package.json', 'pnpm-lock.yaml', '.nvmrc', '.browserslistrc', 'postcss.config.js', 'tailwind.config.js',
                  'config/vite.json', 'config/fork_i18n.json', 'crowdin.yml', '.github/workflows/testes.yml')
PREFIXOS_DE_CONFIG = ('vite.', 'vitest.')
EXTENSOES_DO_JS = ('.js', '.vue', '.ts', '.mjs', '.cjs')


def codigo_js(raiz):
    arquivos = []
    for pasta in ('app', 'scripts'):
        for arquivo in (raiz / pasta).rglob('*'):
            if arquivo.suffix in EXTENSOES_DO_JS and arquivo.is_file() and 'node_modules' not in arquivo.parts:
                arquivos.append(arquivo.read_text(errors='replace'))
    return '\n'.join(arquivos)


def mexe_na_tela(arquivo):
    return arquivo.startswith(PASTAS_DA_TELA) or arquivo in CONFIG_DA_TELA or arquivo.startswith(PREFIXOS_DE_CONFIG)


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument('--alterados', required=True)
    parser.add_argument('--raiz', default='.')
    args = parser.parse_args(argv)

    alterados = [linha for linha in Path(args.alterados).read_text().splitlines() if linha]
    tela = [arquivo for arquivo in alterados if mexe_na_tela(arquivo)]
    if not alterados or tela:
        print(f'Vitest roda: {len(tela)} de {len(alterados)} arquivos mexem na tela', file=sys.stderr)
        print('true')
        return 0
    js = codigo_js(Path(args.raiz))
    citados = [arquivo for arquivo in alterados if arquivo in js]
    if citados:
        print(f'Vitest roda: o código JS lê {", ".join(citados)}', file=sys.stderr)
        print('true')
        return 0
    print(f'PR sem tela: nenhum dos {len(alterados)} arquivos é lido pelo Vitest. A fila de merge roda o Vitest.',
          file=sys.stderr)
    print('false')
    return 0


if __name__ == '__main__':
    sys.exit(main())
