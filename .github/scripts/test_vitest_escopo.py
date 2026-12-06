import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import vitest_escopo  # noqa: E402


class VitestEscopoTest(unittest.TestCase):
    def setUp(self):
        self.raiz = Path(tempfile.mkdtemp())
        (self.raiz / 'app/javascript/dashboard').mkdir(parents=True)
        (self.raiz / 'app/javascript/dashboard/idiomas.js').write_text(
            "import langs from '../../../config/initializers/languages.rb?raw';\n"
            "import casos from '../../../spec/fixtures/casos.json';\n")
        (self.raiz / 'scripts').mkdir()
        (self.raiz / 'scripts/gerar.mjs').write_text("import x from '../config/markdown_embeds.yml';\n")

    def rodar(self, alterados):
        (self.raiz / 'alterados.txt').write_text('\n'.join(alterados) + '\n')
        saida = io.StringIO()
        with contextlib.redirect_stdout(saida), contextlib.redirect_stderr(io.StringIO()):
            vitest_escopo.main(['--alterados', str(self.raiz / 'alterados.txt'), '--raiz', str(self.raiz)])
        return saida.getvalue()

    def test_pr_so_de_servidor_pula_o_vitest(self):
        for alterados in (['app/models/user.rb'], ['app/services/a.rb', 'spec/services/a_spec.rb', 'db/schema.rb'],
                          ['config/routes.rb', 'Gemfile.lock'], ['docs/notas.md'], ['spec/fixtures/outro.json']):
            self.assertEqual(self.rodar(alterados), 'false\n', alterados)

    def test_tela_ou_config_do_build_roda_o_vitest(self):
        for outro in ('app/javascript/dashboard/Botao.vue', 'package.json', 'pnpm-lock.yaml', 'vite.config.ts',
                      'vitest.setup.js', 'vite.shared.ts', 'theme/colors.js', 'tailwind.config.js', 'scripts/guia.mjs',
                      'lib/operator_guide/automacao-passos.json', '.github/workflows/testes.yml', 'config/vite.json',
                      'config/locales/pt_BR.yml', 'crowdin.yml', 'config/fork_i18n.json', 'lib/central_de_ajuda/02/a.md',
                      'docs/central-de-ajuda/a.md'):
            self.assertEqual(self.rodar(['app/models/user.rb', outro]), 'true\n', outro)

    def test_arquivo_que_o_js_le_pelo_caminho_roda_o_vitest(self):
        for lido in ('config/initializers/languages.rb', 'spec/fixtures/casos.json', 'config/markdown_embeds.yml'):
            self.assertEqual(self.rodar(['app/models/user.rb', lido]), 'true\n', lido)

    def test_lista_vazia_roda_o_vitest(self):
        self.assertEqual(self.rodar([]), 'true\n')


if __name__ == '__main__':
    unittest.main()
