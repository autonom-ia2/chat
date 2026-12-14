#!/usr/bin/env python3
"""Num PR que só muda tela ou documentação, reduz o RSpec às specs que leem esses arquivos (#3381).

Só o evento pull_request passa por aqui: a fila de merge roda tudo antes de qualquer coisa entrar na main. Na
dúvida (lista vazia, arquivo fora da regra) devolve a lista inteira e o número de nós de sempre.

Uso: rspec_escopo.py --alterados alterados.txt --specs specs.txt --shards 12
Imprime o número de nós; quando reduz, reescreve specs.txt.
"""
import argparse
import sys
from pathlib import Path

TELA = 'app/javascript/'
DOCS = 'docs/'
# O servidor lê: app/services/autonomia/central_de_ajuda/publicador.rb.
DOCS_DO_SERVIDOR = 'docs/central-de-ajuda/'

# As páginas do servidor chamam estes pelo nome: vite_javascript_tag e _font_preload.html.erb.
TELA_DO_SERVIDOR = ('app/javascript/entrypoints/', 'app/javascript/shared/assets/fonts/')


def so_tela(arquivo):
    if arquivo.startswith(DOCS):
        return not arquivo.startswith(DOCS_DO_SERVIDOR) and not arquivo.endswith('.json')
    if not arquivo.startswith(TELA) or arquivo.startswith(TELA_DO_SERVIDOR):
        return False
    # O servidor lê alguns .json da tela (rodapé do e-mail, variantes do funil, funções da equipe). Tradução, não.
    return not arquivo.endswith('.json') or '/i18n/locale/' in arquivo


def le_tela_ou_docs(spec):
    # Comentário e link citam docs/ sem ler nada: são 39 specs e 6 minutos a mais.
    codigo = [linha for linha in spec.read_text(errors='replace').splitlines() if not linha.lstrip().startswith('#')]
    return any(marca in linha for linha in codigo for marca in ('app/javascript', "'docs/", '"docs/'))


def main(argv=None):
    parser = argparse.ArgumentParser()
    parser.add_argument('--alterados', required=True)
    parser.add_argument('--specs', required=True)
    parser.add_argument('--shards', type=int, required=True)
    parser.add_argument('--raiz', default='.')
    args = parser.parse_args(argv)

    alterados = [linha for linha in Path(args.alterados).read_text().splitlines() if linha]
    specs = [linha for linha in Path(args.specs).read_text().splitlines() if linha]
    fora = [arquivo for arquivo in alterados if not so_tela(arquivo)]
    escolhidas = [spec for spec in specs if le_tela_ou_docs(Path(args.raiz) / spec)] if alterados and not fora else []
    if not escolhidas:
        print(f'RSpec inteiro: {len(fora)} de {len(alterados)} arquivos fora de tela e documentação', file=sys.stderr)
        print(args.shards)
        return 0
    Path(args.specs).write_text('\n'.join(escolhidas) + '\n')
    print(f'PR só de tela ou documentação: {len(escolhidas)} de {len(specs)} specs, em 1 nó. A fila de merge roda tudo.',
          file=sys.stderr)
    print(1)
    return 0


if __name__ == '__main__':
    sys.exit(main())
