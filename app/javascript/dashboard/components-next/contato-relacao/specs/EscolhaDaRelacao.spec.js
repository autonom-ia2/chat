import { mount, flushPromises, enableAutoUnmount } from '@vue/test-utils';
import CrmContatoRelacaoAPI from 'dashboard/api/crmContatoRelacao';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import { useAlert } from 'dashboard/composables';
import {
  criarI18n,
  criarStore,
} from 'dashboard/components-next/painel-do-contato/specs/apoio';
import { emitter } from 'shared/helpers/mitt';
import { RELACAO_MUDOU } from '../relacaoDoContato';
import EscolhaDaRelacao from '../EscolhaDaRelacao.vue';

// #2084/#2085 — "Este contato é": lê do servidor, muda pela escolha, pergunta
// "Arquivar?" só quando sai do funil com card aberto, e só deixa mudar quem a
// tela e o servidor deixam.
vi.mock('dashboard/api/crmContatoRelacao', () => ({
  default: { show: vi.fn(), update: vi.fn() },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const abrir = vi.fn();
const fechar = vi.fn();
const DialogStub = {
  emits: ['confirm', 'close'],
  methods: { open: abrir, close: fechar },
  template: '<div data-test-id="pergunta"><slot name="footer" /></div>',
};
const DEIXAR = '[data-test-id="deixar-aberto"]';

const lido = dados => ({
  data: { relacao: 'interessado', cardsAbertos: 0, podeEditar: true, ...dados },
});

const LIGADA = { contato_relacao: true, agente_sabe_quem_fala: true };
let loja;
const montar = (
  props = {},
  features = { contato_relacao: true },
  attachTo = undefined
) => {
  loja = criarStore(
    { features, contatos: { 9: { id: 9, relacao: 'interessado' } } },
    { 'contacts/getContact': s => id => s.dados.contatos[id] || {} }
  );
  return mount(EscolhaDaRelacao, {
    attachTo,
    props: { contactId: 9, podeEditar: true, ...props },
    global: {
      plugins: [criarI18n(), loja.store],
      stubs: { Dialog: DialogStub },
    },
  });
};

const escolher = async (wrapper, relacao) => {
  const escolha = wrapper.findComponent(ChoiceSelect);
  escolha.vm.$emit('update:modelValue', relacao);
  escolha.vm.$emit('change', relacao);
  await flushPromises();
};

enableAutoUnmount(afterEach);
beforeEach(() => vi.clearAllMocks());

describe('EscolhaDaRelacao', () => {
  it('mostra a frase do que a escolha faz', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido({ relacao: 'parceiro' }));
    const wrapper = montar();
    await flushPromises();

    expect(CrmContatoRelacaoAPI.show).toHaveBeenCalledWith(9);
    expect(wrapper.find('[data-test-id="efeito-da-relacao"]').text()).toContain(
      'não viram card sozinhas'
    );
  });

  it('sem card aberto, grava direto e avisa', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido());
    CrmContatoRelacaoAPI.update.mockResolvedValue({
      data: { relacao: 'parceiro', cardsArquivados: 0, cardsNaoArquivados: 0 },
    });
    const wrapper = montar();
    await flushPromises();

    await escolher(wrapper, 'parceiro');

    expect(abrir).not.toHaveBeenCalled();
    expect(CrmContatoRelacaoAPI.update).toHaveBeenCalledWith(9, {
      relacao: 'parceiro',
      arquivarCards: false,
    });
    expect(useAlert).toHaveBeenCalledWith(
      'Agora este contato é Parceiro do mercado.'
    );
  });

  it.each([
    ['volta ao seletor', false],
    ['fica onde a pessoa já está', true],
  ])('depois de gravar, o foco %s', async (_c, foiParaOutroLugar) => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido());
    CrmContatoRelacaoAPI.update.mockResolvedValue({
      data: { relacao: 'parceiro', cardsArquivados: 0, cardsNaoArquivados: 0 },
    });
    const wrapper = montar({}, undefined, document.body);
    await flushPromises();
    const outro = document.createElement('input');
    document.body.appendChild(outro);
    if (foiParaOutroLugar) outro.focus();

    await escolher(wrapper, 'parceiro');

    expect(document.activeElement).toBe(
      foiParaOutroLugar ? outro : wrapper.find('[role="combobox"]').element
    );
    outro.remove();
  });

  it('com card aberto, pergunta e arquiva quando a pessoa escolhe Arquivar', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido({ cardsAbertos: 2 }));
    CrmContatoRelacaoAPI.update.mockResolvedValue({
      data: {
        relacao: 'nao_e_negocio',
        cardsArquivados: 2,
        cardsNaoArquivados: 0,
      },
    });
    const wrapper = montar();
    await flushPromises();

    await escolher(wrapper, 'nao_e_negocio');
    expect(abrir).toHaveBeenCalled();
    expect(CrmContatoRelacaoAPI.update).not.toHaveBeenCalled();

    wrapper.findComponent(DialogStub).vm.$emit('confirm');
    await flushPromises();

    expect(CrmContatoRelacaoAPI.update).toHaveBeenCalledWith(9, {
      relacao: 'nao_e_negocio',
      arquivarCards: true,
    });
    expect(useAlert).toHaveBeenCalledWith(
      'Agora este contato é Não é negócio. 2 cards arquivados.'
    );
  });

  it('com Deixar, grava sem arquivar', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido({ cardsAbertos: 1 }));
    CrmContatoRelacaoAPI.update.mockResolvedValue({
      data: { relacao: 'parceiro', cardsArquivados: 0, cardsNaoArquivados: 0 },
    });
    const wrapper = montar();
    await flushPromises();

    await escolher(wrapper, 'parceiro');
    await wrapper.find(DEIXAR).trigger('click');
    await flushPromises();

    expect(CrmContatoRelacaoAPI.update).toHaveBeenCalledWith(9, {
      relacao: 'parceiro',
      arquivarCards: false,
    });
    expect(fechar).toHaveBeenCalled();
  });

  it('com Esc ou tocando fora, não grava nada, e a escolha volta ao que era', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido({ cardsAbertos: 1 }));
    const wrapper = montar();
    await flushPromises();

    await escolher(wrapper, 'parceiro');
    wrapper.findComponent(DialogStub).vm.$emit('close');
    await flushPromises();

    expect(CrmContatoRelacaoAPI.update).not.toHaveBeenCalled();
    expect(useAlert).not.toHaveBeenCalled();
    expect(wrapper.findComponent(ChoiceSelect).props('modelValue')).toBe(
      'interessado'
    );
  });

  it('avisa os cards que ficaram abertos porque a regra não deixou arquivar', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido({ cardsAbertos: 2 }));
    CrmContatoRelacaoAPI.update.mockResolvedValue({
      data: { relacao: 'parceiro', cardsArquivados: 1, cardsNaoArquivados: 1 },
    });
    const wrapper = montar();
    await flushPromises();

    await escolher(wrapper, 'parceiro');
    wrapper.findComponent(DialogStub).vm.$emit('confirm');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      'Agora este contato é Parceiro do mercado. 1 card arquivado. 1 card ficou aberto: você não pode arquivá-lo.'
    );
  });

  it('trocar de contato com a pergunta aberta não grava nada', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido({ cardsAbertos: 1 }));
    const wrapper = montar();
    await flushPromises();

    await escolher(wrapper, 'parceiro');
    await wrapper.setProps({ contactId: 10 });
    await flushPromises();
    wrapper.findComponent(DialogStub).vm.$emit('confirm');
    wrapper.findComponent(DialogStub).vm.$emit('close');
    await flushPromises();

    expect(fechar).toHaveBeenCalled();
    expect(CrmContatoRelacaoAPI.update).not.toHaveBeenCalled();
    expect(CrmContatoRelacaoAPI.show).toHaveBeenLastCalledWith(10);
  });

  it('entre Parceiro e Não é negócio não pergunta de novo', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(
      lido({ relacao: 'parceiro', cardsAbertos: 1 })
    );
    CrmContatoRelacaoAPI.update.mockResolvedValue({
      data: {
        relacao: 'nao_e_negocio',
        cardsArquivados: 0,
        cardsNaoArquivados: 0,
      },
    });
    const wrapper = montar();
    await flushPromises();

    await escolher(wrapper, 'nao_e_negocio');

    expect(abrir).not.toHaveBeenCalled();
    expect(CrmContatoRelacaoAPI.update).toHaveBeenCalledWith(9, {
      relacao: 'nao_e_negocio',
      arquivarCards: false,
    });
  });

  it.each([401, 403, 404])(
    'some quando o servidor responde %s (o pai esconde o título)',
    async status => {
      CrmContatoRelacaoAPI.show.mockRejectedValue(
        Object.assign(new Error('x'), { response: { status } })
      );
      const wrapper = montar();
      await flushPromises();

      expect(wrapper.emitted('estado').at(-1)).toEqual(['escondido']);
      expect(wrapper.text()).not.toContain('Não deu para');
    }
  );

  it('volta a escolha e avisa quando o servidor recusa', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido());
    CrmContatoRelacaoAPI.update.mockRejectedValue(new Error('x'));
    const wrapper = montar();
    await flushPromises();

    await escolher(wrapper, 'parceiro');

    expect(wrapper.findComponent(ChoiceSelect).props('modelValue')).toBe(
      'interessado'
    );
    expect(useAlert).toHaveBeenCalledWith(
      'Não deu para mudar agora. Tente de novo.'
    );
  });

  it.each([
    ['a tela não deixa', { podeEditar: false }, {}],
    ['o servidor não deixa', {}, { podeEditar: false }],
  ])('só mostra a relação quando %s', async (_caso, props, dados) => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido(dados));
    const wrapper = montar(props);
    await flushPromises();

    expect(wrapper.findComponent(ChoiceSelect).exists()).toBe(false);
    expect(wrapper.text()).toContain('Interessado');
  });
});

// #4009 — com a chave `agente_sabe_quem_fala`.
describe('EscolhaDaRelacao: pessoa próxima', () => {
  const EU = { id: 7, name: 'Bia' };
  const MARINA = { id: 8, name: 'Marina' };
  // 21/12/2026, 12:00 UTC
  const EM = 1797854400;
  const proxima = dados =>
    lido({
      relacao: 'proxima',
      marcadaEm: EM,
      marcadaPor: EU,
      caixasComAgente: [5],
      ...dados,
    });
  const com = (assignee, extra = {}) => ({
    inbox_id: 5,
    meta: { assignee, assignee_type: extra.tipo || 'User' },
    additional_attributes: extra.atributos || {},
  });
  const IA = { id: 3, name: 'Clara' };
  const efeito = w => w.find('[data-test-id="efeito-da-relacao"]').text();
  const marca = w => w.find('[data-test-id="quem-marcou"]');

  it('sem a chave, a opção não existe e a dica é a de sempre', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido());
    const wrapper = montar();
    await flushPromises();

    const opcoes = wrapper.findComponent(ChoiceSelect).props('options');
    expect(opcoes.map(o => o.value)).toEqual([
      'interessado',
      'parceiro',
      'nao_e_negocio',
    ]);
    expect(opcoes[2].hint).toBe('Engano, propaganda ou pessoal.');
    expect(marca(wrapper).exists()).toBe(false);
  });

  it('com a chave, Pessoa próxima é a segunda, e pessoal deixa de ser Não é negócio', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido());
    const wrapper = montar({}, LIGADA);
    await flushPromises();

    const opcoes = wrapper.findComponent(ChoiceSelect).props('options');
    expect(opcoes.map(o => o.label)).toEqual([
      'Interessado',
      'Pessoa próxima',
      'Parceiro do mercado',
      'Não é negócio',
    ]);
    expect(opcoes[3].hint).toBe('Engano ou propaganda.');
  });

  it.each([
    [
      'marquei eu, sem conversa aberta',
      null,
      EU,
      'Conversa pessoal fica com você. Se for sobre a empresa, a IA responde, sem oferecer nada.',
    ],
    [
      'marcou um colega, conversa na IA',
      com(IA, { tipo: 'AgentBot' }),
      MARINA,
      'Conversa pessoal fica com Marina. Se for sobre a empresa, a IA responde, sem oferecer nada.',
    ],
    [
      'quem marcou saiu',
      com(IA, { tipo: 'AgentBot' }),
      null,
      'Conversa pessoal vai para alguém da equipe. Se for sobre a empresa, a IA responde, sem oferecer nada.',
    ],
    [
      'a conversa está comigo',
      com(EU),
      EU,
      'Enquanto a conversa estiver com você, a IA não responde. Para ela voltar, passe a conversa para a IA.',
    ],
    [
      'a conversa está com um colega',
      com(MARINA),
      EU,
      'Enquanto a conversa estiver com Marina, a IA não responde.',
    ],
    [
      'esperando alguém da equipe',
      com(IA, {
        tipo: 'AgentBot',
        atributos: { bot_handoff_waiting_since: '2026-12-21T12:00:00Z' },
      }),
      EU,
      'Até alguém da equipe assumir, a IA só responde sobre a empresa.',
    ],
  ])('a frase diz o que vale agora: %s', async (_c, conversa, quem, frase) => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(proxima({ marcadaPor: quem }));
    const wrapper = montar({ conversa }, LIGADA);
    await flushPromises();

    expect(efeito(wrapper)).toBe(frase);
  });

  it.each([
    ['ninguém', com(null), EU, 'Quem responde esta conversa é a equipe.'],
    [
      'ninguém, e quem marcou saiu',
      com(null),
      null,
      'Quem responde esta conversa é a equipe.',
    ],
    ['com você', com(EU), MARINA, 'Conversa pessoal fica com você.'],
    ['com a Marina', com(MARINA), EU, 'Conversa pessoal fica com Marina.'],
    [
      'com um robô de fora',
      com(IA, { tipo: 'AgentBot' }),
      EU,
      'Conversa pessoal fica com você.',
    ],
    ['sem conversa aberta', null, EU, 'Conversa pessoal fica com você.'],
    [
      'sem conversa, outra marcou',
      null,
      MARINA,
      'Conversa pessoal fica com Marina.',
    ],
    [
      'sem conversa, quem marcou saiu',
      null,
      null,
      'Conversa pessoal vai para alguém da equipe.',
    ],
  ])(
    'sem agente nesta caixa, a frase não fala da IA: %s',
    async (_c, conversa, marcadaPor, frase) => {
      CrmContatoRelacaoAPI.show.mockResolvedValue(
        proxima({ marcadaPor, caixasComAgente: conversa ? [6] : [] })
      );
      const wrapper = montar({ conversa }, LIGADA);
      await flushPromises();

      expect(efeito(wrapper)).toBe(frase);
    }
  );

  it.each([
    [EU, 'Marcado por você em 21/12/2026'],
    [MARINA, 'Marcado por Marina em 21/12/2026'],
    [null, 'Marcado em 21/12/2026 por alguém que saiu da equipe'],
  ])('diz quem marcou e quando', async (marcadaPor, texto) => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(proxima({ marcadaPor }));
    const wrapper = montar({}, LIGADA);
    await flushPromises();

    expect(marca(wrapper).text()).toBe(texto);
  });

  it('falhou ao marcar: a escolha volta, a tela diz aqui e Tentar de novo repete o pedido', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido());
    CrmContatoRelacaoAPI.update.mockRejectedValueOnce(new Error('x'));
    const wrapper = montar({}, LIGADA);
    await flushPromises();
    await escolher(wrapper, 'proxima');

    expect(wrapper.findComponent(ChoiceSelect).props('modelValue')).toBe(
      'interessado'
    );
    expect(wrapper.find('[data-test-id="erro-da-relacao"]').text()).toBe(
      'Não deu para marcar como Pessoa próxima.'
    );
    expect(useAlert).not.toHaveBeenCalled();

    CrmContatoRelacaoAPI.show.mockResolvedValue(proxima());
    CrmContatoRelacaoAPI.update.mockResolvedValue({
      data: { relacao: 'proxima', cardsArquivados: 0, cardsNaoArquivados: 0 },
    });
    await wrapper.find('[data-test-id="tentar-de-novo"]').trigger('click');
    await flushPromises();

    expect(CrmContatoRelacaoAPI.update).toHaveBeenLastCalledWith(9, {
      relacao: 'proxima',
      arquivarCards: false,
    });
    expect(wrapper.find('[data-test-id="erro-da-relacao"]').exists()).toBe(
      false
    );
    expect(wrapper.findComponent(ChoiceSelect).props('modelValue')).toBe(
      'proxima'
    );
  });

  it.each([
    [1, 'Arquivar o card aberto de Ana?', 'o card continua', 'Deixar aberto'],
    [
      3,
      'Arquivar os 3 cards abertos de Ana?',
      'os cards continuam',
      'Deixar abertos',
    ],
  ])(
    'com %i card aberto, a pergunta diz que ela fica marcada nos dois casos',
    async (cardsAbertos, titulo, trecho, nao) => {
      CrmContatoRelacaoAPI.show.mockResolvedValue(lido({ cardsAbertos }));
      const wrapper = montar({ nome: 'Ana' }, LIGADA);
      await flushPromises();
      await escolher(wrapper, 'proxima');

      const atributos = wrapper.findComponent(DialogStub).attributes();
      expect(abrir).toHaveBeenCalled();
      expect(atributos.title).toBe(titulo);
      expect(atributos.description).toContain(
        'Ana vai ser Pessoa próxima nos dois casos.'
      );
      expect(atributos.description).toContain(trecho);
      expect(wrapper.find(DEIXAR).text()).toBe(nao);
    }
  );

  it('ao gravar, muda o selo na hora e avisa as outras partes da tela', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido());
    CrmContatoRelacaoAPI.update.mockResolvedValue({
      data: { relacao: 'proxima', cardsArquivados: 0, cardsNaoArquivados: 0 },
    });
    const avisos = [];
    const ouvir = aviso => avisos.push(aviso.contactId);
    emitter.on(RELACAO_MUDOU, ouvir);
    const wrapper = montar({}, LIGADA);
    const despachar = vi.spyOn(loja.store, 'dispatch').mockResolvedValue();
    await flushPromises();
    await escolher(wrapper, 'proxima');
    emitter.off(RELACAO_MUDOU, ouvir);

    expect(despachar).toHaveBeenCalledWith('contacts/updateContact', {
      id: 9,
      relacao: 'proxima',
    });
    expect(avisos).toEqual([9]);
    // A leitura da abertura e a de depois de gravar: o próprio aviso não lê de novo.
    expect(CrmContatoRelacaoAPI.show).toHaveBeenCalledTimes(2);
  });

  it('a relação mudou fora daqui: lê de novo', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido());
    const wrapper = montar({}, LIGADA);
    await flushPromises();

    CrmContatoRelacaoAPI.show.mockResolvedValue(proxima());
    loja.dados.contatos = { 9: { id: 9, relacao: 'proxima' } };
    await flushPromises();
    expect(wrapper.findComponent(ChoiceSelect).props('modelValue')).toBe(
      'proxima'
    );

    emitter.emit(RELACAO_MUDOU, { contactId: 9, origem: 'outra' });
    emitter.emit(RELACAO_MUDOU, { contactId: 10, origem: 'outra' });
    await flushPromises();
    expect(CrmContatoRelacaoAPI.show).toHaveBeenCalledTimes(3);
  });

  it.each([
    ['com a marca nova, lê de novo', 'proxima', EM, 2],
    ['igual ao que foi lido, não lê de novo', 'interessado', null, 1],
  ])(
    'o contato chegou durante a primeira leitura, %s',
    async (_c, relacao, em, vezes) => {
      let responder;
      CrmContatoRelacaoAPI.show.mockReturnValueOnce(
        new Promise(ok => {
          responder = ok;
        })
      );
      CrmContatoRelacaoAPI.show.mockResolvedValue(proxima());
      const wrapper = montar({}, LIGADA);
      loja.dados.contatos = { 9: { id: 9, relacao, relacao_marcada_em: em } };
      await flushPromises();
      responder(lido());
      await flushPromises();

      expect(CrmContatoRelacaoAPI.show).toHaveBeenCalledTimes(vezes);
      expect(wrapper.findComponent(ChoiceSelect).props('modelValue')).toBe(
        relacao
      );
    }
  );

  it('outra pessoa respondeu "Não": a relação é a mesma, e quem marcou aparece', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido());
    const wrapper = montar({}, LIGADA);
    await flushPromises();
    expect(marca(wrapper).exists()).toBe(false);

    CrmContatoRelacaoAPI.show.mockResolvedValue(
      lido({ marcadaEm: EM, marcadaPor: MARINA })
    );
    loja.dados.contatos = {
      9: { id: 9, relacao: 'interessado', relacao_marcada_em: EM },
    };
    await flushPromises();
    expect(marca(wrapper).text()).toContain('Marina');
  });

  it('outra pessoa marcou com o "Arquivar?" aberto: a pergunta some sem gravar', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido({ cardsAbertos: 1 }));
    const wrapper = montar({}, LIGADA);
    await flushPromises();
    wrapper
      .findComponent(ChoiceSelect)
      .vm.$emit('update:modelValue', 'proxima');
    wrapper.findComponent(ChoiceSelect).vm.$emit('change', 'proxima');
    await flushPromises();
    expect(abrir).toHaveBeenCalled();

    CrmContatoRelacaoAPI.show.mockResolvedValue(lido({ relacao: 'parceiro' }));
    loja.dados.contatos = { 9: { id: 9, relacao: 'parceiro' } };
    await flushPromises();
    wrapper.findComponent(DialogStub).vm.$emit('close');
    await flushPromises();

    expect(fechar).toHaveBeenCalled();
    expect(CrmContatoRelacaoAPI.update).not.toHaveBeenCalled();
  });

  it('respondeu na conversa antes de a primeira leitura chegar: vale a leitura nova', async () => {
    let responder;
    CrmContatoRelacaoAPI.show.mockReturnValueOnce(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const wrapper = montar({}, LIGADA);
    await flushPromises();
    CrmContatoRelacaoAPI.show.mockResolvedValue(proxima());
    emitter.emit(RELACAO_MUDOU, { contactId: 9, origem: 'faixa' });
    await flushPromises();
    responder(lido());
    await flushPromises();

    expect(wrapper.findComponent(ChoiceSelect).props('modelValue')).toBe(
      'proxima'
    );
  });

  it('o contato chegando ao store não faz ler duas vezes', async () => {
    CrmContatoRelacaoAPI.show.mockReturnValue(new Promise(() => {}));
    montar({ contactId: 12 }, LIGADA);
    await flushPromises();
    loja.dados.contatos = { 12: { id: 12, relacao: 'interessado' } };
    await flushPromises();

    expect(CrmContatoRelacaoAPI.show).toHaveBeenCalledTimes(1);
  });

  it('falhou aqui e a pessoa marcou pela conversa: o aviso de falha sai', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido());
    CrmContatoRelacaoAPI.update.mockRejectedValueOnce(new Error('x'));
    const wrapper = montar({}, LIGADA);
    await flushPromises();
    await escolher(wrapper, 'proxima');
    expect(wrapper.find('[data-test-id="erro-da-relacao"]').exists()).toBe(
      true
    );

    CrmContatoRelacaoAPI.show.mockResolvedValue(proxima());
    emitter.emit(RELACAO_MUDOU, { contactId: 9, origem: 'faixa' });
    await flushPromises();
    expect(wrapper.find('[data-test-id="erro-da-relacao"]').exists()).toBe(
      false
    );
  });

  it('outra pessoa marcou durante a gravação, e ela falhou: vale a marca dela', async () => {
    let falhar;
    CrmContatoRelacaoAPI.show.mockResolvedValue(lido());
    CrmContatoRelacaoAPI.update.mockReturnValueOnce(
      new Promise((_resolve, reject) => {
        falhar = reject;
      })
    );
    const wrapper = montar({}, LIGADA);
    await flushPromises();
    await escolher(wrapper, 'parceiro');
    CrmContatoRelacaoAPI.show.mockResolvedValue(proxima());
    loja.dados.contatos = { 9: { id: 9, relacao: 'proxima' } };
    await flushPromises();
    falhar(new Error('x'));
    await flushPromises();

    expect(wrapper.findComponent(ChoiceSelect).props('modelValue')).toBe(
      'proxima'
    );
  });

  it('a própria gravação não faz ler outra vez, nem quando o evento dela chega', async () => {
    CrmContatoRelacaoAPI.show.mockResolvedValueOnce(lido());
    CrmContatoRelacaoAPI.show.mockResolvedValue(proxima());
    CrmContatoRelacaoAPI.update.mockResolvedValueOnce({
      data: { relacao: 'proxima', marcadaEm: EM },
    });
    const wrapper = montar({}, LIGADA);
    vi.spyOn(loja.store, 'dispatch').mockImplementation((_acao, contato) => {
      loja.dados.contatos = { 9: contato };
    });
    await flushPromises();
    await escolher(wrapper, 'proxima');
    loja.dados.contatos = {
      9: { id: 9, relacao: 'proxima', relacao_marcada_em: EM },
    };
    await flushPromises();

    expect(CrmContatoRelacaoAPI.show).toHaveBeenCalledTimes(2);
  });
});
