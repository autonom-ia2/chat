import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import rspec_escopo  # noqa: E402

TELA = 'app/javascript/dashboard/components/Botao.vue'


class RspecEscopoTest(unittest.TestCase):
    def setUp(self):
        self.raiz = Path(tempfile.mkdtemp())
        (self.raiz / 'spec').mkdir()
        (self.raiz / 'spec/le_tela_spec.rb').write_text("Rails.root.join('app/javascript/dashboard/x.js')")
        (self.raiz / 'spec/le_doc_spec.rb').write_text("Rails.root.join('docs/manual.md')")
        (self.raiz / 'spec/servidor_spec.rb').write_text("  # ver docs/a.md e app/javascript/b.js\nx = 'https://a.com/docs/b'")
        self.todas = ['spec/le_doc_spec.rb', 'spec/le_tela_spec.rb', 'spec/servidor_spec.rb']

    def rodar(self, alterados):
        (self.raiz / 'alterados.txt').write_text('\n'.join(alterados) + '\n')
        (self.raiz / 'specs.txt').write_text('\n'.join(self.todas) + '\n')
        saida = io.StringIO()
        with contextlib.redirect_stdout(saida), contextlib.redirect_stderr(io.StringIO()):
            rspec_escopo.main(['--alterados', str(self.raiz / 'alterados.txt'), '--specs', str(self.raiz / 'specs.txt'),
                               '--shards', '12', '--raiz', str(self.raiz)])
        return saida.getvalue(), (self.raiz / 'specs.txt').read_text().split()

    def test_so_tela_roda_as_specs_que_leem_a_tela_em_um_no(self):
        for alterados in ([TELA], [TELA, 'docs/3000-x/prints/a.png'], ['docs/notas.md'],
                          ['app/javascript/dashboard/i18n/locale/pt_BR/crm.json']):
            self.assertEqual(self.rodar(alterados), ('1\n', ['spec/le_doc_spec.rb', 'spec/le_tela_spec.rb']), alterados)

    def test_qualquer_outro_arquivo_roda_tudo(self):
        for outro in ('app/models/user.rb', 'package.json', 'theme/colors.js', '.github/workflows/testes.yml', 'db/schema.rb',
                      'spec/le_tela_spec.rb', 'app/javascript/dashboard/x/variantes.json', 'docs/central-de-ajuda/a.md',
                      'app/javascript/entrypoints/widget.js', 'app/javascript/shared/assets/fonts/a.woff2',
                      'docs/dados.json', 'app/javascripts/x.js', 'config/locales/pt_BR.yml', '"app/javascript/a\\303\\247.js"'):
            self.assertEqual(self.rodar([TELA, outro]), ('12\n', self.todas), outro)

    def test_lista_vazia_roda_tudo(self):
        self.assertEqual(self.rodar([]), ('12\n', self.todas))

    def test_sem_spec_que_leia_a_tela_roda_tudo(self):
        self.todas = ['spec/servidor_spec.rb']
        self.assertEqual(self.rodar([TELA]), ('12\n', self.todas))


if __name__ == '__main__':
    unittest.main()
