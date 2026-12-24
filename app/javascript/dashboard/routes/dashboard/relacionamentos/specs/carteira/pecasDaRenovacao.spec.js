import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import { reportarSemDados } from 'dashboard/helper/sentryPrivacy';
import ControlesDeSeguros from '../../components/carteira/ControlesDeSeguros.vue';
import HistoriaDoSeguro from '../../components/carteira/HistoriaDoSeguro.vue';
import RenovacaoDoSeguro from '../../components/carteira/RenovacaoDoSeguro.vue';
import BarraDeResultado from '../../components/carteira/renovacao/BarraDeResultado.vue';
import CampoDeDias from '../../components/carteira/renovacao/CampoDeDias.vue';
import ConviteDasRenovacoes from '../../components/carteira/renovacao/ConviteDasRenovacoes.vue';
import DialogoMotivo from '../../components/carteira/renovacao/DialogoMotivo.vue';
import SeloDoSeguro from '../../components/carteira/SeloDoSeguro.vue';
import OndeFicamAsRenovacoes from '../../components/carteira/renovacao/OndeFicamAsRenovacoes.vue';
import { FALTAS } from '../../carteira/ajustesDaRenovacao';
import { baixarArquivo } from '../../carteira/exportarHistoria';
import { daCarteira } from './apoio';

// As peças da renovação no funil (#2898), com o texto de verdade em pt_BR: o
// diálogo do motivo em um toque, a parte "Renovação" da gaveta, o convite da
// aba Seguros, os atalhos da faixa de controles, as peças de "Ajustar
// renovações", a barra dos resultados e o "Exportar" do histórico. Todos os
// dados são inventados.
vi.mock('dashboard/api/relacionamentosSeguros', () => ({ default: {} }));
vi.mock('dashboard/components-next/dialog/Dialog.vue', async () => ({
  default: (await import('./apoio')).DialogoFalso,
}));
vi.mock('../../carteira/exportarHistoria', async importOriginal => ({
  ...(await importOriginal()),
  baixarArquivo: vi.fn(),
}));
vi.mock('dashboard/helper/sentryPrivacy', async importOriginal => ({
  ...(await importOriginal()),
  reportarSemDados: vi.fn(),
}));

withFullI18n('pt_BR');

let montada;
const montar = (Peca, props = {}) => {
  montada = mount(Peca, { attachTo: document.body, props });
  return montada;
};
afterEach(() => {
  montada?.unmount();
  montada = null;
  baixarArquivo.mockClear();
  reportarSemDados.mockClear();
});

const RENOVACAO = {
  cardId: 88,
  funil: 'Renovação',
  etapa: 'A vencer',
  desfecho: null,
  cuida: 'Bruna Teixeirão',
};
const seguroCom = (renovacao, resto = {}) => ({
  id: 7,
  renovacao: { ...RENOVACAO, ...renovacao },
  renovadoEm: null,
  motivo: null,
  motivoEscrito: '',
  apoliceNova: false,
  ...resto,
});

describe('o diálogo "Por que não renovou?"', () => {
  const abrir = async () => {
    const w = montar(DialogoMotivo);
    w.vm.abrir();
    await w.vm.$nextTick();
    return w;
  };
  const umToque = w => w.findAll(daCarteira('motivo-de-um-toque'));
  const aberto = w => w.find('[data-dialogo-falso]').exists();

  it('oferece os quatro motivos de um toque e o caminho para escrever outro', async () => {
    const w = await abrir();

    expect(w.get('[data-relacionamentos="titulo-do-dialogo"]').text()).toBe(
      'Por que não renovou?'
    );
    expect(umToque(w).map(botao => botao.text())).toEqual([
      'Achou caro',
      'Foi para outra corretora',
      'Vendeu o bem',
      'Não respondeu',
    ]);
    expect(w.get(daCarteira('motivo-outro')).text()).toBe('Outro motivo');
    expect(w.find(daCarteira('motivo-escrito')).exists()).toBe(false);
  });

  it('um toque no motivo já guarda e fecha', async () => {
    const w = await abrir();

    await w.get('[data-motivo="outra_corretora"]').trigger('click');

    expect(w.emitted('escolher')).toEqual([[{ motivo: 'outra_corretora' }]]);
    expect(aberto(w)).toBe(false);
  });

  // O segundo toque chega com o diálogo ainda fechando.
  it('dois toques seguidos no motivo guardam uma vez só', async () => {
    const w = await abrir();
    const botao = w.get('[data-motivo="achou_caro"]');

    botao.trigger('click');
    await botao.trigger('click');

    expect(w.emitted('escolher')).toEqual([[{ motivo: 'achou_caro' }]]);
  });

  it('aberto de novo, o diálogo volta a guardar', async () => {
    const w = await abrir();
    await w.get('[data-motivo="achou_caro"]').trigger('click');

    w.vm.abrir();
    await w.vm.$nextTick();
    await w.get('[data-motivo="vendeu_o_bem"]').trigger('click');

    expect(w.emitted('escolher')).toEqual([
      [{ motivo: 'achou_caro' }],
      [{ motivo: 'vendeu_o_bem' }],
    ]);
  });

  it('"Outro motivo" abre a linha de escrever e leva o foco até ela', async () => {
    const w = await abrir();

    await w.get(daCarteira('motivo-outro')).trigger('click');
    await w.vm.$nextTick();

    const campo = w.get(daCarteira('motivo-escrito'));
    expect(document.activeElement).toBe(campo.element);
    expect(w.find(daCarteira('motivo-outro')).exists()).toBe(false);
    expect(w.emitted('escolher')).toBeUndefined();
  });

  it('salvar sem escrever diz o que falta e não guarda nada', async () => {
    const w = await abrir();
    await w.get(daCarteira('motivo-outro')).trigger('click');
    await w.get(daCarteira('motivo-escrito')).setValue('   ');

    await w.get('[data-confirmar]').trigger('click');

    expect(w.get(daCarteira('falta-o-motivo')).text()).toBe(
      'Escreva o motivo ou toque em um dos motivos acima.'
    );
    expect(w.get(daCarteira('motivo-escrito')).attributes('aria-invalid')).toBe(
      'true'
    );
    expect(w.emitted('escolher')).toBeUndefined();
    expect(aberto(w)).toBe(true);
  });

  it('o motivo escrito vai sem os espaços das pontas, como "outro"', async () => {
    const w = await abrir();
    await w.get(daCarteira('motivo-outro')).trigger('click');
    await w.get(daCarteira('motivo-escrito')).setValue('  Mudou de país ');

    await w.get('[data-confirmar]').trigger('click');

    expect(w.emitted('escolher')).toEqual([
      [{ motivo: 'outro', texto: 'Mudou de país' }],
    ]);
    expect(aberto(w)).toBe(false);
  });

  it('Enter na linha de escrever também salva', async () => {
    const w = await abrir();
    await w.get(daCarteira('motivo-outro')).trigger('click');
    const campo = w.get(daCarteira('motivo-escrito'));
    await campo.setValue('Vendeu a empresa');

    await campo.trigger('keydown', { key: 'Enter' });

    expect(w.emitted('escolher')).toEqual([
      [{ motivo: 'outro', texto: 'Vendeu a empresa' }],
    ]);
  });

  it('abrir de novo começa do zero', async () => {
    const w = await abrir();
    await w.get(daCarteira('motivo-outro')).trigger('click');
    await w.get(daCarteira('motivo-escrito')).setValue('Rascunho');
    await w.get('[data-cancelar]').trigger('click');

    w.vm.abrir();
    await w.vm.$nextTick();

    expect(w.find(daCarteira('motivo-escrito')).exists()).toBe(false);
    expect(w.find(daCarteira('motivo-outro')).exists()).toBe(true);
    expect(w.emitted('escolher')).toBeUndefined();
  });
});

describe('a parte "Renovação" da gaveta do seguro', () => {
  const situacao = w => w.get(daCarteira('situacao-da-renovacao')).text();
  const abrir = (seguro, podeEditar = true) =>
    montar(RenovacaoDoSeguro, { seguro, podeEditar });

  it('aberta: diz o funil, a etapa e quem cuida, e leva ao card', async () => {
    const w = abrir(seguroCom());

    expect(situacao(w)).toBe('A renovação está em “A vencer”.');
    expect(w.get(daCarteira('quem-cuida')).text()).toBe(
      'Quem cuida: Bruna Teixeirão'
    );
    expect(w.find(daCarteira('dizer-o-motivo')).exists()).toBe(false);

    await w.get(daCarteira('abrir-no-crm')).trigger('click');

    expect(w.emitted('abrirCard')).toEqual([[88]]);
  });

  it('sem card e sem quem cuida, não mostra o link nem a linha', () => {
    const w = abrir(seguroCom({ cardId: null, cuida: null }));

    expect(w.find(daCarteira('abrir-no-crm')).exists()).toBe(false);
    expect(w.find(daCarteira('quem-cuida')).exists()).toBe(false);
  });

  // Quem não enxerga o card da renovação a recebe só com o desfecho: para
  // essa pessoa a renovação é só leitura.
  it('só com o desfecho, aberta: diz que está em andamento e quem marca o resultado, e mais nada', () => {
    const w = abrir({ ...seguroCom(), renovacao: { desfecho: null } });

    expect(situacao(w)).toBe(
      'A renovação está em andamento. Quem cuida dela marca se renovou ou não.'
    );
    expect(w.findAll('button')).toHaveLength(0);
    expect(w.find(daCarteira('quem-cuida')).exists()).toBe(false);
    expect(w.find(daCarteira('abrir-no-crm')).exists()).toBe(false);
    expect(w.findAll('p')).toHaveLength(1);
    expect(w.text()).not.toContain('undefined');
    expect(w.text()).not.toContain('{');
  });

  it('só com o desfecho, perdida sem motivo: lê como terminou, sem convite para dizer o motivo', () => {
    const w = abrir({
      ...seguroCom(),
      renovacao: { desfecho: 'nao_renovou' },
    });

    expect(situacao(w)).toBe('Não renovou. Ninguém disse o motivo.');
    expect(w.find(daCarteira('dizer-o-motivo')).exists()).toBe(false);
    expect(w.find(daCarteira('abrir-no-crm')).exists()).toBe(false);
    expect(w.findAll('button')).toHaveLength(0);
  });

  it('renovou: diz se a apólice nova já foi guardada', () => {
    const renovou = seguroCom(
      { desfecho: 'renovou' },
      { renovadoEm: 1790000000 }
    );

    expect(situacao(abrir(renovou))).toBe(
      'Renovou. Falta guardar a apólice nova.'
    );
    montada.unmount();
    expect(situacao(abrir({ ...renovou, apoliceNova: true }))).toBe(
      'Renovou. A apólice nova já está guardada.'
    );
  });

  it('não renovou: escreve o motivo de um toque por extenso', () => {
    const w = abrir(
      seguroCom({ desfecho: 'nao_renovou' }, { motivo: 'achou_caro' })
    );

    expect(situacao(w)).toBe('Não renovou: achou caro.');
    expect(w.find(daCarteira('dizer-o-motivo')).exists()).toBe(false);
  });

  it('não renovou por outro motivo: escreve o que a pessoa escreveu', () => {
    const w = abrir(
      seguroCom(
        { desfecho: 'nao_renovou' },
        { motivo: 'outro', motivoEscrito: 'Mudou de país' }
      )
    );

    expect(situacao(w)).toBe('Não renovou. Motivo: Mudou de país');
  });

  it('não renovou e ninguém disse por quê: convida quem pode alterar a dizer', async () => {
    const w = abrir(seguroCom({ desfecho: 'nao_renovou' }));

    expect(situacao(w)).toBe('Não renovou. Ninguém disse o motivo.');
    const botao = w.get(daCarteira('dizer-o-motivo'));
    expect(botao.text()).toBe('Dizer por que não renovou');

    await botao.trigger('click');

    expect(w.emitted('dizerMotivo')).toHaveLength(1);
  });

  it('fechada pelo cancelamento do seguro: diz que o seguro foi cancelado', () => {
    const w = abrir(
      seguroCom(
        { desfecho: 'nao_renovou' },
        { motivo: 'cancelou', canceladoEm: 1790000000 }
      )
    );

    expect(situacao(w)).toBe('Não renovou: o seguro foi cancelado.');
    expect(w.find(daCarteira('dizer-o-motivo')).exists()).toBe(false);
  });

  it('motivo que a tela não conhece: só "Não renovou", sem a chave crua e sem convite', () => {
    const w = abrir(
      seguroCom({ desfecho: 'nao_renovou' }, { motivo: 'motivo_de_amanha' })
    );

    expect(situacao(w)).toBe('Não renovou.');
    expect(w.text()).not.toContain('motivo_de_amanha');
    expect(w.text()).not.toContain('MOTIVO');
    expect(w.find(daCarteira('dizer-o-motivo')).exists()).toBe(false);
  });

  it('quem só pode ver não é convidado a dizer o motivo', () => {
    const w = abrir(seguroCom({ desfecho: 'nao_renovou' }), false);

    expect(w.find(daCarteira('dizer-o-motivo')).exists()).toBe(false);
    expect(w.find(daCarteira('abrir-no-crm')).exists()).toBe(true);
  });
});

// O SeloDoSeguro tem duas raízes (o selo do seguro e, ao lado, "De outra
// corretora"): o selo do seguro se acha pela marca dele, não pela raiz.
describe('o selo de um seguro que a tela não conhece', () => {
  const seloDoSeguro = w => w.get('[data-carteira="selo"]');

  it('vira "Seguro" em cor neutra, sem mostrar a chave do catálogo', () => {
    const w = montar(SeloDoSeguro, {
      seguro: { id: 7, selo: 'suspenso', dias: 5 },
    });

    expect(w.text()).toBe('Seguro');
    expect(seloDoSeguro(w).attributes('data-selo')).toBe('neutro');
  });

  it('o selo conhecido continua com o nome e a cor dele', () => {
    const w = montar(SeloDoSeguro, {
      seguro: { id: 7, selo: 'em_renovacao', dias: 5 },
    });

    expect(w.text()).toBe('Em renovação');
    expect(seloDoSeguro(w).attributes('data-selo')).toBe('azul');
  });
});

// #3057 (revisão) — na linha da aba Seguros (`comPrazo`) o selo diz o prazo
// de verdade; fora dela continua "Vence logo".
describe('o selo com o prazo', () => {
  const texto = (dias, comPrazo = true) =>
    montar(SeloDoSeguro, {
      seguro: { id: 7, selo: 'ativo', dias },
      comPrazo,
    })
      .get('[data-carteira="selo"]')
      .text();

  it.each([
    [0, 'Vence hoje'],
    [1, 'Vence amanhã'],
    [3, 'Vence em 3 dias'],
    [30, 'Vence em 30 dias'],
  ])('%i dias: "%s"', (dias, esperado) => {
    expect(texto(dias)).toBe(esperado);
  });

  it('longe de vencer continua "Ativo"; sem `comPrazo`, "Vence logo"', () => {
    expect(texto(31)).toBe('Ativo');
    expect(texto(3, false)).toBe('Vence logo');
  });

  it('o vencido diz "Vencido", nunca um prazo', () => {
    const w = montar(SeloDoSeguro, {
      seguro: { id: 7, selo: 'vencido', dias: -2 },
      comPrazo: true,
    });
    expect(w.get('[data-carteira="selo"]').text()).toBe('Vencido');
  });
});

describe('o convite para escolher o funil das renovações', () => {
  const fonteCom = resposta => ({
    ajustes: vi.fn().mockResolvedValue(resposta),
  });
  const abrir = async fonte => {
    const w = montar(ConviteDasRenovacoes, { fonte });
    await flushPromises();
    return w;
  };
  const convite = w => w.find(daCarteira('convite-das-renovacoes'));
  const SEM_FUNIL = { funilId: null, etapaId: null, dias: 60 };

  it('conta que ainda não escolheu: uma frase e um botão', async () => {
    const w = await abrir(
      fonteCom({ ajustes: SEM_FUNIL, semPermissao: false })
    );

    expect(convite(w).text()).toContain(
      'Escolha em que funil as renovações aparecem.'
    );
    const botao = w.get(daCarteira('escolher-funil-das-renovacoes'));
    expect(botao.text()).toBe('Escolher o funil');
    expect(botao.classes()).toContain('basis-full');
    expect(botao.classes()).toContain('whitespace-nowrap');

    await botao.trigger('click');

    expect(w.emitted('escolher')).toHaveLength(1);
  });

  it('conta que já escolheu não vê nada', async () => {
    const w = await abrir(
      fonteCom({ ajustes: { ...SEM_FUNIL, funilId: 3, etapaId: 31 } })
    );

    expect(convite(w).exists()).toBe(false);
  });

  it.each([
    ['ARQUIVADO', 'O funil das renovações foi arquivado.'],
    ['APAGADO', 'O funil ou a etapa das renovações não existe mais.'],
  ])(
    'o funil escolhido parou (%s): o convite volta e diz por quê',
    async (estado, frase) => {
      const w = await abrir(
        fonteCom({
          ajustes: { ...SEM_FUNIL, funilId: 3, etapaId: 31 },
          semPermissao: false,
          funilParou: estado,
        })
      );

      expect(convite(w).attributes('data-estado')).toBe(estado);
      expect(convite(w).text()).toContain(frase);
      expect(convite(w).text()).toContain(
        'Enquanto ninguém escolhe outro funil, a renovação dos seguros perto de vencer não aparece em funil nenhum.'
      );
      const botao = w.get(daCarteira('escolher-funil-das-renovacoes'));
      expect(botao.text()).toBe('Escolher outro funil');
      expect(botao.attributes('disabled')).toBeUndefined();

      await botao.trigger('click');

      expect(w.emitted('escolher')).toHaveLength(1);
    }
  );

  it('o funil parou, mas quem olha não pode mudar: sem convite', async () => {
    const w = await abrir(
      fonteCom({
        ajustes: { ...SEM_FUNIL, funilId: 3, etapaId: 31 },
        semPermissao: true,
        funilParou: 'ARQUIVADO',
      })
    );

    expect(convite(w).exists()).toBe(false);
  });

  it('quem o servidor não deixa mudar não é convidado', async () => {
    const w = await abrir(fonteCom({ ajustes: SEM_FUNIL, semPermissao: true }));

    expect(convite(w).exists()).toBe(false);
  });

  it('se a leitura falhar, o convite só não aparece, e a falha fica registrada', async () => {
    const falha = new Error('Network Error');
    const w = await abrir({ ajustes: vi.fn().mockRejectedValue(falha) });

    expect(convite(w).exists()).toBe(false);
    expect(reportarSemDados).toHaveBeenCalledWith(falha, {
      tela: 'relacionamentos_convite_das_renovacoes',
    });
  });

  it('sem falha, nada é registrado', async () => {
    await abrir(fonteCom({ ajustes: SEM_FUNIL, semPermissao: false }));

    expect(reportarSemDados).not.toHaveBeenCalled();
  });

  it('as frases do convite falam do funil, sem palavra de sistema', async () => {
    const w = await abrir(
      fonteCom({ ajustes: SEM_FUNIL, semPermissao: false })
    );

    expect(convite(w).text()).toContain(
      'Enquanto ninguém escolhe, a renovação dos seguros perto de vencer não aparece em funil nenhum.'
    );
    expect(convite(w).text()).not.toContain('card');
  });
});

// #3057 (revisão) — os dois atalhos moram num só botão-menu "Renovações ▾",
// no desktop e no celular: a faixa fica com menos controles do mesmo peso.
describe('os atalhos da renovação na faixa de controles', () => {
  const abrir = (props = {}) =>
    montar(ControlesDeSeguros, { ordem: 'vence_primeiro', ...props });
  const RENOVACOES = daCarteira('renovacoes');
  const gatilhoDe = w => w.get(`${RENOVACOES} [aria-haspopup="menu"]`);
  const doMenu = w =>
    w
      .findAll(`${RENOVACOES} [role="menuitem"]`)
      .map(item => [item.attributes('data-acao'), item.text()]);

  it('"Ver como foram" aparece para todos; "Ajustar renovações" só para quem pode mudar', () => {
    const quemSoVe = abrir();

    expect(gatilhoDe(quemSoVe).text()).toBe('Renovações');
    expect(doMenu(quemSoVe)).toEqual([
      ['resultados', 'Ver como foram as renovações'],
    ]);
    quemSoVe.unmount();

    const quemMuda = abrir({ podeAjustar: true });

    expect(doMenu(quemMuda)).toEqual([
      ['resultados', 'Ver como foram as renovações'],
      ['ajustar', 'Ajustar renovações'],
    ]);
  });

  it('cada atalho avisa a página com o próprio evento', async () => {
    const w = abrir({ podeAjustar: true });

    await gatilhoDe(w).trigger('click');
    await w.get('[role="menuitem"][data-acao="resultados"]').trigger('click');
    await gatilhoDe(w).trigger('click');
    await w.get('[role="menuitem"][data-acao="ajustar"]').trigger('click');

    expect(w.emitted('resultados')).toHaveLength(1);
    expect(w.emitted('ajustar')).toHaveLength(1);
  });

  it('o menu tem texto (não é um "⋯"), aparece em toda largura e abre para baixo', () => {
    const w = abrir({ podeAjustar: true });

    expect(gatilhoDe(w).attributes('aria-label')).toBeUndefined();
    expect(w.get(RENOVACOES).classes()).not.toContain('sm:hidden');
    expect(w.get('[role="menu"]').classes()).toContain('top-full');
    expect(w.find(daCarteira('resultados')).exists()).toBe(false);
    expect(w.find(daCarteira('ajustar')).exists()).toBe(false);
  });
});

describe('quantos dias antes', () => {
  const abrir = (modelValue = 60) =>
    montar(CampoDeDias, { modelValue, id: 'dias-antes' });
  const mudancas = w => w.emitted('update:modelValue');

  it('mostra o número e tem um botão de cada lado, com nome', () => {
    const w = abrir();

    expect(w.get('#dias-antes').element.value).toBe('60');
    expect(w.get('[data-dias="menos"]').attributes('aria-label')).toBe(
      'Um dia a menos'
    );
    expect(w.get('[data-dias="mais"]').attributes('aria-label')).toBe(
      'Um dia a mais'
    );
    expect(w.get('[data-dias="menos"]').classes()).toContain('size-11');
  });

  it('os botões andam de um em um e não passam de 1', async () => {
    const w = abrir(1);

    await w.get('[data-dias="menos"]').trigger('click');
    await w.get('[data-dias="mais"]').trigger('click');

    expect(mudancas(w)).toEqual([[1], [2]]);
  });

  it('o que a pessoa escreve vira número, e o que não é número vira nada', async () => {
    const w = abrir();
    const campo = w.get('#dias-antes');

    await campo.setValue('45');
    await campo.setValue('quarenta');
    await campo.setValue('');

    expect(mudancas(w)).toEqual([[45], [null], [null]]);
  });

  it('acompanha o número que muda por fora', async () => {
    const w = abrir();

    await w.setProps({ modelValue: 59 });

    expect(w.get('#dias-antes').element.value).toBe('59');
  });

  it('com o número faltando, o campo fica marcado e aponta para o aviso', () => {
    const w = montar(CampoDeDias, {
      modelValue: null,
      id: 'dias-antes',
      invalido: true,
      descritoPor: 'aviso',
    });
    const campo = w.get('#dias-antes');

    expect(campo.element.value).toBe('');
    expect(campo.attributes('aria-invalid')).toBe('true');
    expect(campo.attributes('aria-describedby')).toBe('aviso');
  });
});

describe('onde ficam as renovações', () => {
  const FUNIS = [
    {
      id: 1,
      nome: 'Renovação',
      etapas: [
        { id: 11, nome: 'A vencer' },
        { id: 12, nome: 'Em conversa' },
      ],
    },
    { id: 2, nome: 'Vendas', etapas: [{ id: 21, nome: 'Novo contato' }] },
  ];
  const SEM_ESCOLHA = { funilId: null, etapaId: null, dias: 60 };
  const abrir = (modelValue = SEM_ESCOLHA, resto = {}) =>
    montar(OndeFicamAsRenovacoes, { modelValue, funis: FUNIS, ...resto });
  const escolhas = w => w.findAllComponents(ChoiceSelect);
  const rotulos = escolha => escolha.props('options').map(o => o.label);

  it('conta sem funil: diz o que fazer e leva ao CRM, sem lista vazia', async () => {
    const w = abrir(SEM_ESCOLHA, { funis: [] });

    expect(w.get(daCarteira('sem-funil')).text()).toContain(
      'Sua conta ainda não tem funil. Crie um funil no CRM e volte aqui para escolher.'
    );
    expect(escolhas(w)).toHaveLength(0);
    expect(w.find('button[disabled]').exists()).toBe(false);

    await w.get(daCarteira('abrir-crm')).trigger('click');

    expect(w.emitted('abrirCrm')).toHaveLength(1);
  });

  it('sem funil escolhido, só o funil é perguntado', () => {
    const w = abrir();

    expect(escolhas(w)).toHaveLength(1);
    expect(rotulos(escolhas(w)[0])).toEqual(['Renovação', 'Vendas']);
    expect(w.find(daCarteira('escolher-etapa')).exists()).toBe(false);
  });

  it('escolher o funil já escolhe a primeira etapa dele', () => {
    const w = abrir();

    escolhas(w)[0].vm.$emit('update:modelValue', 2);

    expect(w.emitted('update:modelValue')).toEqual([
      [{ ...SEM_ESCOLHA, funilId: 2, etapaId: 21 }],
    ]);
  });

  it('com o funil escolhido, as etapas são as dele, e dá para trocar', () => {
    const escolhido = { ...SEM_ESCOLHA, funilId: 1, etapaId: 11 };
    const w = abrir(escolhido);
    const [, etapa] = escolhas(w);

    expect(rotulos(etapa)).toEqual(['A vencer', 'Em conversa']);

    etapa.vm.$emit('update:modelValue', 12);

    expect(w.emitted('update:modelValue')).toEqual([
      [{ ...escolhido, etapaId: 12 }],
    ]);
  });

  it('o que falta fica marcado e aponta para o aviso de quem usa', () => {
    const w = abrir(SEM_ESCOLHA, { falta: FALTAS.FUNIL, idDoAviso: 'aviso' });
    const [funil] = escolhas(w);

    expect(funil.props('invalid')).toBe(true);
    expect(funil.props('describedBy')).toBe('aviso');
  });

  // O funil pode existir sem etapa nenhuma: uma escolha de etapa vazia
  // deixaria a pessoa sem saída (o Salvar pede a etapa, e não há etapa).
  describe('o funil escolhido que não tem etapa', () => {
    const COM_UM_VAZIO = [...FUNIS, { id: 3, nome: 'Novo', etapas: [] }];
    const NO_VAZIO = { ...SEM_ESCOLHA, funilId: 3, etapaId: null };
    const abrirNoVazio = (resto = {}) =>
      abrir(NO_VAZIO, { funis: COM_UM_VAZIO, ...resto });

    it('diz que o funil não tem etapa e leva ao CRM, sem escolha vazia nem botão desligado', async () => {
      const w = abrirNoVazio();

      expect(w.get(daCarteira('funil-sem-etapa')).text()).toContain(
        'Esse funil ainda não tem etapa. Escolha outro funil, ou crie uma etapa nele no CRM e volte aqui.'
      );
      expect(w.find(daCarteira('escolher-etapa')).exists()).toBe(false);
      expect(escolhas(w)).toHaveLength(1);
      expect(w.find('button[disabled]').exists()).toBe(false);

      await w.get(daCarteira('abrir-crm')).trigger('click');

      expect(w.emitted('abrirCrm')).toHaveLength(1);
    });

    it('a pessoa ainda pode escolher outro funil', () => {
      const w = abrirNoVazio();

      expect(rotulos(escolhas(w)[0])).toEqual(['Renovação', 'Vendas', 'Novo']);

      escolhas(w)[0].vm.$emit('update:modelValue', 1);

      expect(w.emitted('update:modelValue')).toEqual([
        [{ ...NO_VAZIO, funilId: 1, etapaId: 11 }],
      ]);
    });

    it('o que falta é outro funil: o funil fica marcado e recebe o foco', () => {
      const w = abrirNoVazio({ falta: FALTAS.SEM_ETAPA, idDoAviso: 'aviso' });
      const [funil] = escolhas(w);

      expect(funil.props('invalid')).toBe(true);
      expect(funil.props('describedBy')).toBe('aviso');

      w.vm.focar(FALTAS.SEM_ETAPA);

      expect(document.activeElement?.id).toBe(funil.props('triggerId'));
    });

    it('o funil com etapa continua perguntando a etapa', () => {
      const w = abrir(
        { ...SEM_ESCOLHA, funilId: 1, etapaId: 11 },
        { funis: COM_UM_VAZIO }
      );

      expect(w.find(daCarteira('funil-sem-etapa')).exists()).toBe(false);
      expect(w.find(daCarteira('escolher-etapa')).exists()).toBe(true);
    });
  });
});

describe('uma barra dos resultados', () => {
  const abrir = (parte, total) =>
    montar(BarraDeResultado, {
      nome: 'Achou caro',
      valor: `${parte}`,
      parte,
      total,
    });
  const barra = w => w.get('[data-largura]');

  it('escreve o nome e o número, e a barra é só desenho', () => {
    const w = abrir(7, 9);

    expect(w.text()).toContain('Achou caro');
    expect(w.text()).toContain('7');
    expect(barra(w).attributes('data-largura')).toBe('78');
    expect(barra(w).classes()).toContain('w-[75%]');
    expect(barra(w).element.parentElement.getAttribute('aria-hidden')).toBe(
      'true'
    );
  });

  it('enche de vez só quando é tudo, e sem total fica vazia', () => {
    expect(barra(abrir(4, 4)).classes()).toContain('w-full');
    montada.unmount();
    expect(barra(abrir(0, 0)).classes()).toContain('w-0');
  });
});

describe('o histórico com a renovação e o "Exportar"', () => {
  const QUANDO = new Date(2026, 10, 10, 9, 30).getTime() / 1000;
  const AGORA = new Date(2026, 10, 12, 10).getTime();
  const passo = (tipo, resto = {}) => ({
    tipo,
    quando: QUANDO,
    quem: null,
    valores: {},
    mudancas: null,
    ...resto,
  });
  const ITENS = [
    passo('nao_renovou', {
      quem: { nome: 'Bruna Teixeirão' },
      valores: { motivo: 'achou_caro' },
    }),
    passo('card_nasceu'),
  ];
  const abrir = (props = {}) =>
    montar(HistoriaDoSeguro, { itens: ITENS, agora: AGORA, ...props });
  const frases = w =>
    w.findAll(daCarteira('item-da-historia')).map(item => item.text());

  it('conta os passos da renovação com o motivo por extenso', () => {
    const [naoRenovou, comecou] = frases(abrir());

    expect(naoRenovou).toContain('Não renovou: achou caro.');
    expect(naoRenovou).toContain('Bruna Teixeirão');
    expect(comecou).toContain('A renovação começou.');
  });

  it('diz o que a equipe confirmou na conversa (#4148)', () => {
    const [cliente, pdf] = frases(
      abrir({
        itens: [passo('cliente_confirmado'), passo('pdf_confirmado')],
      })
    );

    expect(cliente).toContain('A equipe confirmou de quem é o seguro.');
    expect(pdf).toContain('A equipe confirmou que o PDF é só deste seguro.');
  });

  it('escreve o motivo escrito e o número da apólice anterior', () => {
    const w = abrir({
      itens: [
        passo('nao_renovou_outro', { valores: { texto: 'Mudou de país' } }),
        passo('apolice_nova', { valores: { anterior: 'AT-000451' } }),
        passo('renovou'),
      ],
    });
    const [outro, nova, renovou] = frases(w);

    expect(outro).toContain('Não renovou. Motivo: Mudou de país');
    expect(nova).toContain(
      'Apólice nova guardada. A anterior era a nº AT-000451.'
    );
    expect(renovou).toContain('Renovou.');
  });

  it('a renovação que começou diz quem cuida; sem o nome, só que começou', () => {
    const w = abrir({
      itens: [
        passo('renovacao_card_nasceu', {
          valores: { funil: 4471, cuida: 'Bruna Teixeirão', cuida_id: 8852 },
        }),
        passo('renovacao_card_nasceu'),
        passo('renovacao_card_nasceu', { valores: { funil: 4471 } }),
      ],
    });
    const [comQuem, semValores, semDono] = frases(w);

    expect(comQuem).toContain(
      'A renovação começou. Quem cuida: Bruna Teixeirão.'
    );
    // Do passo, a tela usa só o nome: o funil e o id de quem cuida não saem.
    expect(w.text()).not.toContain('4471');
    expect(w.text()).not.toContain('8852');
    [semValores, semDono].forEach(frase => {
      expect(frase).toContain('A renovação começou.');
      expect(frase).not.toContain('Quem cuida');
      expect(frase).not.toContain('{');
    });
  });

  // #3043 (E8.1) — do nascimento, do sexo e do CEP a história não guarda o
  // valor: diz só que mudou. A placa e a classe de bônus têm antes e depois.
  it('os dados do segurado: o pessoal só "mudou", o resto com antes e depois', () => {
    const w = abrir({
      itens: [
        passo('corrigido', {
          mudancas: [
            { campo: 'nascimento', antes_vazio: true },
            { campo: 'cep', antes_vazio: false },
            { campo: 'placa', antes: null, depois: 'EXM0A00' },
            { campo: 'bonus', antes: 4, depois: 5 },
          ],
        }),
        passo('dados_lidos_pdf'),
      ],
    });
    const [corrigido, lido] = frases(w);

    expect(corrigido).toContain('Nascimento do segurado: mudou');
    expect(corrigido).toContain('CEP: mudou');
    expect(corrigido).toContain(
      'Placa do veículo: era não informado, ficou EXM0A00'
    );
    expect(corrigido).toContain(
      'Classe de bônus: era Classe 4, ficou Classe 5'
    );
    expect(lido).toContain(
      'Dados do segurado lidos do PDF guardado, para a cotação.'
    );
  });

  // #3175 — o seguro do Agger conta por onde chegou, o que o PDF completou e o
  // que o Agger mudou, sem "Algo mudou neste seguro" e sem nome de pessoa no
  // que o sistema fez sozinho.
  it('o seguro do Agger: chegada, PDF lido e atualização, com o que mudou', () => {
    const w = abrir({
      itens: [
        passo('chegou_de_novo', {
          valores: { leitura: 31 },
          mudancas: [{ campo: 'valor', antes: 2400, depois: 2600 }],
        }),
        passo('pdf_lido', {
          valores: { leitura: 30 },
          mudancas: [
            { campo: 'valor', antes: null, depois: 2400 },
            { campo: 'cep', antes_vazio: true },
          ],
        }),
        passo('pdf_anexado', { valores: { leitura: 30 } }),
        passo('chegou_agger', { quem: { nome: 'Bruna Teixeirão' } }),
      ],
    });
    // O valor em reais leva espaço duro depois do "R$".
    const [deNovo, lido, anexado, chegou] = frases(w).map(frase =>
      frase.replaceAll('\u00a0', ' ')
    );

    expect(deNovo).toContain('Atualizado pelo Agger.');
    expect(deNovo).toContain('era R$ 2.400,00, ficou R$ 2.600,00');
    expect(lido).toContain('PDF lido. O que estava em branco foi completado.');
    expect(lido).toContain('era não informado, ficou R$ 2.400,00');
    expect(lido).toContain('CEP: mudou');
    expect(anexado).not.toContain('Bruna');
    expect(anexado).toContain('PDF guardado.');
    expect(chegou).toContain('Chegou pelo Agger.');
    expect(chegou).toContain('Bruna Teixeirão');
    expect(w.text()).not.toContain('Algo mudou neste seguro.');
    expect(w.text()).not.toContain('Chegou de novo por planilha.');
  });

  // #4143 — o lembrete da renovação ao cliente.
  it('o lembrete ao cliente diz quantos dias antes saiu, e quando não chegou', () => {
    const w = abrir({
      itens: [
        passo('aviso_nao_saiu', { valores: { marco: 15 } }),
        passo('aviso_renovacao_enviado', { valores: { marco: 30 } }),
      ],
    });
    const [naoChegou, saiu] = frases(w);

    expect(naoChegou).toContain(
      'O lembrete da renovação não chegou ao cliente.'
    );
    expect(saiu).toContain(
      'Lembrete da renovação enviado ao cliente, 30 dias antes do fim.'
    );
  });

  it.each([
    [{ recusa: 'nao_e_apolice' }, null, 'não parece ser uma apólice'],
    [{ recusa: 'nao_deu_para_ler' }, null, 'Não deu para ler o PDF guardado.'],
    [{ lido: true }, null, 'Não tinha nada em branco para completar.'],
    [{}, null, 'Não deu para ler o PDF guardado.'],
  ])(
    'o PDF lido sem completar nada (%j) diz por quê',
    (valores, mudancas, frase) => {
      const [lido] = frases(
        abrir({ itens: [passo('pdf_lido', { valores, mudancas })] })
      );

      expect(lido).toContain(frase);
    }
  );

  it('desfazer o resultado conta o que foi desfeito e quem desfez', () => {
    const w = abrir({
      itens: [
        passo('desfez_desfecho', {
          quem: { nome: 'Bruna Teixeirão' },
          valores: { anterior: 'renovou' },
        }),
        passo('desfez_desfecho', { valores: { anterior: 'nao_renovou' } }),
        passo('desfez_desfecho'),
      ],
    });
    const [renovou, naoRenovou, semDizer] = frases(w);

    expect(renovou).toContain(
      'O "Renovou" foi desfeito. O seguro voltou a estar em renovação.'
    );
    expect(renovou).toContain('Bruna Teixeirão');
    expect(naoRenovou).toContain(
      'O "Não renovou" foi desfeito. O seguro voltou a estar em renovação.'
    );
    expect(semDizer).toContain(
      'Resultado da renovação desfeito. O seguro voltou a estar em renovação.'
    );
  });

  it('o seguro cancelado com a renovação aberta conta os dois passos', () => {
    const [naoRenovou, cancelado] = frases(
      abrir({
        itens: [
          passo('nao_renovou', { valores: { motivo: 'cancelou' } }),
          passo('cancelado'),
        ],
      })
    );

    expect(naoRenovou).toContain('Não renovou: o seguro foi cancelado.');
    expect(cancelado).toContain('Seguro marcado como cancelado.');
  });

  it.each(['endosso_guardado', 'passo_de_amanha'])(
    'o passo %s, que a tela ainda não conhece, vira uma frase neutra: nunca a chave crua',
    async tipo => {
      const w = abrir({
        podeExportar: true,
        itens: [passo(tipo, { quem: { nome: 'Bruna Teixeirão' } })],
      });
      const [frase] = frases(w);

      expect(frase).toContain('Algo mudou neste seguro.');
      expect(frase).toContain('Bruna Teixeirão');
      expect(frase).not.toContain('HISTORIA');
      expect(frase).not.toContain(tipo.toUpperCase());

      await w.get(daCarteira('exportar-historico')).trigger('click');

      const [, conteudo] = baixarArquivo.mock.calls[0];
      expect(conteudo).toContain('"Algo mudou neste seguro."');
      expect(conteudo).not.toContain('HISTORIA');
    }
  );

  it('motivo que a tela não conhece: o passo diz só "Não renovou."', () => {
    const [frase] = frases(
      abrir({
        itens: [passo('nao_renovou', { valores: { motivo: 'de_amanha' } })],
      })
    );

    expect(frase).toContain('Não renovou.');
    expect(frase).not.toContain('Não renovou:');
    expect(frase).not.toContain('DE_AMANHA');
  });

  it('passo que chega sem o detalhe usa a frase curta', () => {
    const [semMotivo] = frases(abrir({ itens: [passo('nao_renovou')] }));

    expect(semMotivo).toContain('Não renovou.');
    expect(semMotivo).not.toContain('{');
    expect(semMotivo).not.toContain('Não renovou:');
  });

  it('"Exportar" só aparece para quem pode exportar, e com passo para exportar', () => {
    const exportar = w => w.find(daCarteira('exportar-historico'));

    expect(exportar(abrir()).exists()).toBe(false);
    montada.unmount();
    expect(exportar(abrir({ podeExportar: true, itens: [] })).exists()).toBe(
      false
    );
    montada.unmount();
    expect(exportar(abrir({ podeExportar: true })).text()).toBe('Exportar');
  });

  it('"Exportar" baixa o que está na tela, num arquivo de nome neutro', async () => {
    const w = abrir({ podeExportar: true });

    await w.get(daCarteira('exportar-historico')).trigger('click');

    expect(baixarArquivo).toHaveBeenCalledTimes(1);
    const [nome, conteudo] = baixarArquivo.mock.calls[0];
    const [cabecalho, primeira, segunda] = conteudo.split('\r\n');
    expect(nome).toBe('historico-do-seguro.csv');
    expect(cabecalho).toContain('"Data";"Hora";"O que aconteceu";"Quem fez"');
    expect(primeira).toContain('"Não renovou: achou caro."');
    expect(primeira).toContain('"Bruna Teixeirão"');
    expect(segunda).toContain('"A renovação começou.";""');
    expect(conteudo.split('\r\n')).toHaveLength(3);
    expect(w.emitted('exportado')).toHaveLength(1);
  });
});
