import { createMemoryHistory, createRouter } from 'vue-router';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import en from 'dashboard/i18n/locale/en/agents.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/agents.json';
import marcaDaAkad from 'dashboard/assets/images/contratados/akad-seguros.svg';
import marcaDaJustos from 'dashboard/assets/images/contratados/justos.svg';
import marcaDaUniversal from 'dashboard/assets/images/contratados/universal-assistance.svg';
import { routes } from '../../../autonomia.routes';
import {
  ACESSO_BROKER_E_CNPJ,
  ACESSO_USUARIO_E_SENHA,
  DESCRITORES,
  MODELO_GARANTIA,
  MODELO_JUSTOS,
  MODELO_UNIVERSAL,
  MODELOS_CONTRATADOS,
  descritorDe,
} from '../../constants/contratados';
import { FORMULARIOS_DO_ACESSO } from '../../components/pagina/formulariosDoAcesso';
import AcessoDaSeguradoraForm from '../../components/pagina/AcessoDaSeguradoraForm.vue';
import AcessoDaCorretoraJustosForm from '../../components/pagina/AcessoDaCorretoraJustosForm.vue';

// #3273 — cada agente pronto que a tela conhece tem um descritor (constants/contratados.js): a marca, o prefixo dos
// textos dele no i18n, o jeito de cadastrar o acesso e para onde a tela navega. Um modelo novo que esqueça uma peça
// quebra aqui, e não na tela de quem contrata.
const store = vi.hoisted(() => ({ getters: {}, dispatch: vi.fn() }));
vi.mock('dashboard/store', () => ({ default: store }));
vi.mock('dashboard/api/autonomia/contratados', () => ({ default: {} }));

// Os textos que a tela lê pelo prefixo do modelo: o cartão (ContratadoCartao), a página do modelo
// (ContratadoModeloPage, menos o "Voltar", que é fixo) e o que nomeia o fornecedor no bloco da página do agente
// (ContratadoNaPagina). O resto é genérico e mora em AGENTS.CONTRATADOS.
const CHAVES_DO_MODELO = [
  'CARTAO.TITULO',
  'CARTAO.TEXTO',
  'CARTAO.PRECISA',
  'MODELO.TITULO',
  'MODELO.TEXTO',
  'MODELO.CONTRATAR',
  'MODELO.SEM_CHAVE_DE_IA.TITULO',
  'MODELO.SEM_CHAVE_DE_IA.TEXTO',
  'MODELO.SEM_CHAVE_DE_IA.TEXTO_SEM_ADMIN',
  'MODELO.SEM_CHAVE_DE_IA.ACAO',
  'MODELO.FAZ_TITULO',
  'MODELO.FAZ.DUVIDAS',
  'MODELO.FAZ.COTA',
  'MODELO.FAZ.ESCOLHE',
  'MODELO.FAZ.PROPOSTA',
  'MODELO.PRECISA_TITULO',
  'MODELO.PRECISA.DADOS',
  'MODELO.PRECISA.LOGIN',
  'MODELO.PRECISA.LOGIN_DETALHE',
  'MODELO.PRECISA.CANAL',
  'MODELO.PRONTO',
  'MODELO.EXEMPLO_TITULO',
  'MODELO.EXEMPLO_SR',
  'MODELO.EXEMPLO_NOME',
  'MODELO.EXEMPLO_CORRETORA',
  'MODELO.CONVERSA.CLIENTE_1',
  'MODELO.CONVERSA.AGENTE_1',
  'MODELO.CONVERSA.CLIENTE_2',
  'MODELO.CONVERSA.AGENTE_2',
  'MODELO.CONVERSA.CLIENTE_3',
  'MODELO.CONVERSA.AGENTE_3',
  'MODELO.CONVERSA.CLIENTE_4',
  'MODELO.CONVERSA.AGENTE_4',
  'PAGINA.ACESSO_TITULO',
  'PAGINA.BASE_OFICIAL',
  'PAGINA.SABE_OFICIAL',
  'PAGINA.ALTERAR_ACESSO_ARIA',
  'PAGINA.CADASTRAR_ACESSO_ARIA',
  'PAGINA.AVISO_RECUSADO.TITULO',
  'PAGINA.AVISO_RECUSADO.GARANTIA',
  'PAGINA.AVISO_RECUSADO.GARANTIA_SEM_ACESSO',
  'PAGINA.AVISO_RECUSADO.ACAO',
  'ACESSO.SO_ADMIN',
];

const CATALOGOS = { en, pt_BR: ptBR };

const textoDe = (catalogo, caminho) =>
  caminho.split('.').reduce((no, parte) => no?.[parte], catalogo);

const roteador = createRouter({ history: createMemoryHistory(), routes });

describe('descritores dos agentes contratados (#3273)', () => {
  it('a lista de modelos é a dos descritores, e a Universal está nela', () => {
    expect(MODELOS_CONTRATADOS).toEqual(Object.keys(DESCRITORES));
    expect(MODELOS_CONTRATADOS).toContain(MODELO_UNIVERSAL);
  });

  it('a Universal tem a marca e guarda o prefixo e o acesso de sempre (nenhuma chave mudou de lugar)', () => {
    expect(descritorDe(MODELO_UNIVERSAL)).toEqual(
      expect.objectContaining({
        marca: marcaDaUniversal,
        prefixo: 'AGENTS.CONTRATADOS',
        acesso: ACESSO_USUARIO_E_SENHA,
      })
    );
    expect(descritorDe(MODELO_UNIVERSAL).destino(MODELO_UNIVERSAL)).toEqual({
      name: 'autonomia_contratado_modelo',
      params: { modelo: MODELO_UNIVERSAL },
    });
  });

  // #3273 (T18) — o segundo modelo: rota própria, sem `:modelo` (R-P30), e o formulário do ID e do CNPJ.
  it('Justos tem marca, prefixo, rota e formulário', () => {
    const justos = descritorDe(MODELO_JUSTOS);
    expect(MODELOS_CONTRATADOS).toContain(MODELO_JUSTOS);
    expect(justos).toEqual(
      expect.objectContaining({
        marca: marcaDaJustos,
        prefixo: 'AGENTS.CONTRATADOS.JUSTOS',
        acesso: ACESSO_BROKER_E_CNPJ,
      })
    );
    expect(justos.destino(MODELO_JUSTOS)).toEqual({
      name: 'autonomia_contratado_justos',
    });
    expect(
      roteador.resolve({ ...justos.destino(), params: { accountId: '9' } }).path
    ).toBe('/app/accounts/9/agents/prontos/seguro_auto_justos');
    expect(FORMULARIOS_DO_ACESSO[ACESSO_BROKER_E_CNPJ]).toBe(
      AcessoDaCorretoraJustosForm
    );
  });

  // #3967 — login e senha como a Universal, com os textos e a rota dele.
  it('o Seguro Garantia Akad tem marca, prefixo, rota e formulário', () => {
    const garantia = descritorDe(MODELO_GARANTIA);
    expect(garantia).toEqual(
      expect.objectContaining({
        marca: marcaDaAkad,
        prefixo: 'AGENTS.CONTRATADOS.GARANTIA',
        acesso: ACESSO_USUARIO_E_SENHA,
      })
    );
    expect(
      roteador.resolve({ ...garantia.destino(), params: { accountId: '9' } })
        .path
    ).toBe('/app/accounts/9/agents/prontos/seguro_garantia_akad');
  });

  it('modelo que a tela não conhece não tem descritor', () => {
    expect(descritorDe('modelo_que_nao_existe')).toBeNull();
  });

  describe.each(MODELOS_CONTRATADOS)('%s', modelo => {
    const descritor = descritorDe(modelo);

    it('todo modelo de MODELOS_CONTRATADOS tem marca, prefixo, destino com nome de rota registrada e formulário de acesso conhecido', () => {
      expect(descritor.marca).toBeTruthy();
      expect(descritor.prefixo.startsWith('AGENTS.')).toBe(true);

      const { name, params = {} } = descritor.destino(modelo);
      expect(routes.map(rota => rota.name)).toContain(name);
      const resolvida = roteador.resolve({
        name,
        params: { accountId: '9', ...params },
      });
      expect(resolvida.name).toBe(name);
      expect(resolvida.matched.length).toBeGreaterThan(0);

      expect(Object.keys(FORMULARIOS_DO_ACESSO)).toContain(descritor.acesso);
    });

    // A rota genérica da página do modelo só abre com a flag da Universal: outro modelo que a reaproveite mandaria para
    // fora a conta que tem a flag dele e não a da Bia. Cada modelo navega para uma rota com a própria flag (R-P30).
    it('só a Universal navega para uma rota guardada pela flag da Universal', () => {
      const { name } = descritor.destino(modelo);
      const rota = routes.find(r => r.name === name);
      expect(
        rota.meta.featureFlag === FEATURE_FLAGS.AGENTE_SEGURO_VIAGEM_UNIVERSAL
      ).toBe(modelo === MODELO_UNIVERSAL);
    });

    it.each(Object.keys(CATALOGOS))(
      'tem em %s todo texto que a tela lê pelo prefixo',
      locale => {
        const faltando = CHAVES_DO_MODELO.filter(chave => {
          const texto = textoDe(
            CATALOGOS[locale],
            `${descritor.prefixo}.${chave}`
          );
          return typeof texto !== 'string' || !texto.trim();
        });
        expect(faltando).toEqual([]);
      }
    );
  });

  // O formulário de login e senha lê tudo pelo prefixo do modelo (#3967): o modelo novo tem as mesmas chaves da Universal, e
  // nenhum texto dele fala da Universal.
  it.each(Object.keys(CATALOGOS))(
    'em %s, o acesso da Akad tem todas as chaves do acesso da Universal, sem o nome dela',
    locale => {
      const chaves = (no, caminho = '') =>
        typeof no === 'string'
          ? [caminho]
          : Object.entries(no).flatMap(([chave, dentro]) =>
              chaves(dentro, `${caminho}.${chave}`)
            );
      const { ACESSO, GARANTIA } = CATALOGOS[locale].AGENTS.CONTRATADOS;
      expect(chaves(GARANTIA.ACESSO).sort()).toEqual(chaves(ACESSO).sort());
      expect(JSON.stringify(GARANTIA)).not.toContain('Universal');
    }
  );

  it('o acesso de login e senha abre o formulário do portal (AcessoDaSeguradoraForm)', () => {
    expect(FORMULARIOS_DO_ACESSO[ACESSO_USUARIO_E_SENHA]).toBe(
      AcessoDaSeguradoraForm
    );
  });
});
