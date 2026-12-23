import { mount, flushPromises, enableAutoUnmount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import CrmContatoRelacaoAPI from 'dashboard/api/crmContatoRelacao';
import { criarStore } from 'dashboard/components-next/painel-do-contato/specs/apoio';
import textos from 'dashboard/i18n/locale/pt_BR/pessoaProxima.json';
import textosDoPainel from 'dashboard/i18n/locale/pt_BR/painelDoContato.json';
import { useAlert } from 'dashboard/composables';
import { emitter } from 'shared/helpers/mitt';
import PerguntaDaPessoaProxima from '../PerguntaDaPessoaProxima.vue';
import { RELACAO_MUDOU } from '../relacaoDoContato';

// #4009 — a pergunta no topo da conversa do Instagram: o servidor decide se ela existe; aqui, o que a pessoa vê e toca.
vi.mock('dashboard/api/crmContatoRelacao', () => ({
  default: { show: vi.fn(), update: vi.fn() },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

let contactId = 100;
let loja;
const montar = (papel = 'administrator', conversa = null, contatos = null) => {
  // Um contato por teste: o "Agora não" vale enquanto a página está aberta.
  contactId += 1;
  loja = criarStore(
    {
      papel,
      features: { contato_relacao: true, agente_sabe_quem_fala: true },
      contatos: contatos || {
        [contactId]: {
          id: contactId,
          name: '🌸 Ana Souza',
          relacao: 'interessado',
        },
      },
    },
    { 'contacts/getContact': s => id => s.dados.contatos[id] || {} }
  );
  vi.spyOn(loja.store, 'dispatch').mockImplementation((_acao, contato) => {
    loja.dados.contatos = { ...loja.dados.contatos, [contato.id]: contato };
  });
  return mount(PerguntaDaPessoaProxima, {
    attachTo: document.body,
    props: { contactId, conversa },
    global: {
      plugins: [
        loja.store,
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: { ...textos, ...textosDoPainel } },
        }),
      ],
    },
  });
};
const perguntar = (sim, caixasComAgente = [5]) =>
  CrmContatoRelacaoAPI.show.mockResolvedValue({
    data: {
      perguntar: sim,
      marcadaEm: 5,
      marcadaPor: { id: 7, name: 'Bia' },
      caixasComAgente,
    },
  });
const MARINA = { id: 8, name: 'Marina' };
const marcadoAgora = marca =>
  CrmContatoRelacaoAPI.show.mockResolvedValue({
    data: { marcadaEm: 9, caixasComAgente: [5], ...marca },
  });
const gravou = (relacao, marcadaEm = 5) =>
  CrmContatoRelacaoAPI.update.mockResolvedValueOnce({
    data: { relacao, marcadaEm, perguntar: true },
  });
// A gravação que falha é repetida uma vez por dentro: só a segunda falha aparece.
const naoGravou = () =>
  CrmContatoRelacaoAPI.update
    .mockRejectedValueOnce(new Error('x'))
    .mockRejectedValueOnce(new Error('x'));
const faixa = w => w.find('[data-pergunta-da-pessoa-proxima]');
// Cada toque vem depois do anterior com folga; `tocarDeNovo` é o segundo toque de quem toca duas vezes.
let agora = 0;
const tocarDeNovo = async (w, seletor) => {
  agora += 400;
  await w.find(seletor).trigger('click');
  await flushPromises();
};
const tocar = async (w, seletor) => {
  agora += 5000;
  await w.find(seletor).trigger('click');
  await flushPromises();
};
const SIM = '[data-resposta="sim"]';
const NAO = '[data-resposta="nao"]';

enableAutoUnmount(afterEach);
beforeEach(() => {
  vi.resetAllMocks();
  vi.spyOn(Date, 'now').mockImplementation(() => agora);
});

describe('PerguntaDaPessoaProxima', () => {
  it('pergunta pelo primeiro nome, sem o emoji', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();

    expect(faixa(w).text()).toContain('Ana é uma pessoa próxima de você?');
    expect(w.find(SIM).text()).toBe('Sim, é próxima');
    expect(w.find(NAO).text()).toBe('Não');
  });

  it.each([
    ['o servidor diz que não há pergunta', () => perguntar(false)],
    [
      'a leitura falha',
      () => CrmContatoRelacaoAPI.show.mockRejectedValue(new Error('x')),
    ],
  ])('não aparece quando %s', async (_caso, preparar) => {
    preparar();
    const w = montar();
    await flushPromises();

    expect(faixa(w).exists()).toBe(false);
  });

  it('quem não é administrador nem chega a perguntar ao servidor', async () => {
    perguntar(true);
    const w = montar('agent');
    await flushPromises();

    expect(CrmContatoRelacaoAPI.show).not.toHaveBeenCalled();
    expect(faixa(w).exists()).toBe(false);
  });

  it('Sim marca e confirma; Desfazer volta ao que era, com a pergunta', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();

    gravou('proxima');
    await tocar(w, SIM);
    expect(CrmContatoRelacaoAPI.update).toHaveBeenCalledWith(contactId, {
      relacao: 'proxima',
      arquivarCards: false,
      marcaVista: null,
    });
    expect(faixa(w).text()).toContain('Ana é pessoa próxima.');
    expect(document.activeElement).toBe(faixa(w).element);

    gravou('interessado', null);
    await tocar(w, '[data-desfazer]');
    expect(CrmContatoRelacaoAPI.update).toHaveBeenLastCalledWith(contactId, {
      relacao: 'interessado',
      arquivarCards: false,
      desfazer: true,
      marcaVista: 5,
    });
    expect(w.find(SIM).exists()).toBe(true);
  });

  it('o Desfazer diz sobre qual resposta ele vale', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();

    CrmContatoRelacaoAPI.show.mockResolvedValue({
      data: {
        perguntar: false,
        marcadaPor: { id: 7, name: 'Bia' },
        marcadaEm: 5,
        caixasComAgente: [5],
      },
    });
    CrmContatoRelacaoAPI.update.mockResolvedValueOnce({
      data: { relacao: 'proxima', marcadaEm: 5 },
    });
    await tocar(w, SIM);
    gravou('interessado');
    await tocar(w, '[data-desfazer]');

    expect(CrmContatoRelacaoAPI.update).toHaveBeenLastCalledWith(contactId, {
      relacao: 'interessado',
      arquivarCards: false,
      desfazer: true,
      marcaVista: 5,
    });
  });

  it('outra pessoa respondeu antes: a faixa sai e diz quem marcou, e como', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();

    marcadoAgora({ relacao: 'proxima', marcadaPor: MARINA });
    CrmContatoRelacaoAPI.update.mockResolvedValueOnce({
      data: { relacao: 'proxima', marcadaEm: 4, recusada: true },
    });
    await tocar(w, NAO);

    expect(faixa(w).exists()).toBe(false);
    expect(useAlert).toHaveBeenCalledWith(
      'Marina já marcou Ana como Pessoa próxima.'
    );
    expect(loja.dados.contatos[contactId].relacao).toBe('proxima');
  });

  it.each([
    [
      'um colega marcou',
      () => marcadoAgora({ relacao: 'parceiro', marcadaPor: MARINA }),
      'Marina já marcou Ana como Parceiro do mercado.',
    ],
    [
      'a própria pessoa marcou em outra aba',
      () =>
        marcadoAgora({
          relacao: 'parceiro',
          marcadaPor: { id: 7, name: 'Bia' },
        }),
      'Você já marcou Ana como Parceiro do mercado.',
    ],
    [
      'quem marcou saiu da conta',
      () => marcadoAgora({ relacao: 'parceiro', marcadaPor: null }),
      'Alguém da equipe já respondeu sobre Ana.',
    ],
    [
      'a leitura falhou',
      () => CrmContatoRelacaoAPI.show.mockRejectedValue(new Error('rede')),
      'Alguém da equipe já respondeu sobre Ana.',
    ],
  ])(
    'o Desfazer de uma tela velha não desfaz: a faixa sai e avisa; %s',
    async (_c, preparar, texto) => {
      perguntar(true);
      const w = montar();
      await flushPromises();
      gravou('proxima');
      await tocar(w, SIM);
      useAlert.mockClear();

      preparar();
      CrmContatoRelacaoAPI.update.mockResolvedValueOnce({
        data: {
          relacao: 'parceiro',
          marcadaEm: 9,
          recusada: true,
          perguntar: false,
        },
      });
      await tocar(w, '[data-desfazer]');

      expect(faixa(w).exists()).toBe(false);
      expect(useAlert).toHaveBeenCalledTimes(1);
      expect(useAlert).toHaveBeenCalledWith(texto);
    }
  );

  it('a rede falhou uma vez: grava na segunda, sem aviso nenhum', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    CrmContatoRelacaoAPI.update.mockRejectedValueOnce(new Error('rede'));
    gravou('proxima');
    await tocar(w, SIM);

    expect(faixa(w).text()).toContain('Ana é pessoa próxima.');
  });

  it('o servidor recusou o pedido: não insiste', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    CrmContatoRelacaoAPI.update.mockRejectedValueOnce(
      Object.assign(new Error('x'), { response: { status: 403 } })
    );
    await tocar(w, SIM);

    expect(CrmContatoRelacaoAPI.update).toHaveBeenCalledTimes(1);
    expect(w.find('[data-erro]').exists()).toBe(true);
  });

  it.each([
    ['da própria pessoa: está pronto', 7, true],
    ['de outra pessoa: diz que já responderam', 8, false],
  ])(
    'gravou, a resposta se perdeu e a segunda vez foi recusada; a marca é %s',
    async (_c, id, pronto) => {
      perguntar(true);
      const w = montar();
      await flushPromises();
      CrmContatoRelacaoAPI.update
        .mockRejectedValueOnce(new Error('rede'))
        .mockResolvedValueOnce({
          data: { relacao: 'proxima', marcadaEm: 5, recusada: true },
        });
      CrmContatoRelacaoAPI.show.mockResolvedValue({
        data: {
          relacao: 'proxima',
          marcadaPor: { id, name: 'Bia' },
          marcadaEm: 5,
          caixasComAgente: [5],
        },
      });
      await tocar(w, SIM);

      expect(faixa(w).exists()).toBe(pronto);
      expect(useAlert).toHaveBeenCalledTimes(pronto ? 0 : 1);
    }
  );

  it('já desfeito em outra aba: a pergunta volta, sem dizer que alguém respondeu', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    gravou('proxima');
    await tocar(w, SIM);
    useAlert.mockClear();

    CrmContatoRelacaoAPI.update.mockResolvedValueOnce({
      data: {
        relacao: 'interessado',
        marcadaEm: null,
        recusada: true,
        perguntar: true,
      },
    });
    await tocar(w, '[data-desfazer]');

    expect(w.find(SIM).exists()).toBe(true);
    expect(useAlert).not.toHaveBeenCalled();
  });

  it('Não também é resposta: grava Interessado e confirma', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();

    gravou('interessado');
    await tocar(w, NAO);
    expect(CrmContatoRelacaoAPI.update).toHaveBeenCalledWith(contactId, {
      relacao: 'interessado',
      arquivarCards: false,
      marcaVista: null,
    });
    expect(faixa(w).text()).toContain('Nada muda com Ana.');
    await tocar(w, '[data-fechar]');
    expect(faixa(w).exists()).toBe(false);
  });

  it('enquanto salva, só o botão tocado gira e nada mais aceita toque', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    CrmContatoRelacaoAPI.update.mockReturnValueOnce(new Promise(() => {}));
    await tocar(w, NAO);

    expect(w.find(NAO).text()).toBe('Salvando…');
    expect(w.find(SIM).text()).toBe('Sim, é próxima');
    [SIM, NAO, '[data-fechar]'].forEach(seletor =>
      expect(w.find(seletor).attributes('disabled')).toBeDefined()
    );
  });

  it('falhou ao salvar: a pergunta fica, diz o que fazer, e o foco volta ao botão', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    naoGravou();
    await tocar(w, SIM);

    expect(w.find('[data-erro]').text()).toBe(
      'Não deu para salvar. Toque na resposta de novo.'
    );
    expect(document.activeElement).toBe(w.find(SIM).element);

    gravou('proxima');
    await tocar(w, SIM);
    expect(faixa(w).text()).toContain('Ana é pessoa próxima.');
  });

  it.each([
    [SIM, 'proxima', 'Ana continua como Pessoa próxima.'],
    [NAO, 'interessado', 'Nada mudou com Ana.'],
  ])(
    'falhou ao desfazer: diz o que continua valendo e tenta de novo',
    async (botao, relacao, apoio) => {
      perguntar(true);
      const w = montar();
      await flushPromises();
      gravou(relacao);
      await tocar(w, botao);
      naoGravou();
      await tocar(w, '[data-desfazer]');

      expect(faixa(w).text()).toContain('Não deu para desfazer.');
      expect(faixa(w).text()).toContain(apoio);
      expect(w.find('[data-desfazer]').text()).toBe('Tentar de novo');

      gravou('interessado');
      await tocar(w, '[data-desfazer]');
      expect(w.find(SIM).exists()).toBe(true);
      expect(w.find('[data-erro]').exists()).toBe(false);
    }
  );

  it('Agora não: some sem gravar e não volta ao reabrir a conversa', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    await tocar(w, '[data-fechar]');

    expect(faixa(w).exists()).toBe(false);
    expect(CrmContatoRelacaoAPI.update).not.toHaveBeenCalled();

    const deNovo = mount(PerguntaDaPessoaProxima, {
      props: { contactId },
      global: { plugins: [loja.store], mocks: { $t: k => k } },
    });
    await flushPromises();
    expect(faixa(deNovo).exists()).toBe(false);
  });

  it('outra pessoa respondeu: a pergunta some', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    perguntar(false);
    loja.dados.contatos = {
      [contactId]: {
        id: contactId,
        name: 'Ana',
        relacao: 'interessado',
        relacao_marcada_em: 5,
      },
    };
    await flushPromises();

    expect(faixa(w).exists()).toBe(false);
  });

  it('mudou no painel: a confirmação que já não vale some', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    gravou('proxima');
    await tocar(w, SIM);
    emitter.emit(RELACAO_MUDOU, { contactId, origem: 'painel' });
    await flushPromises();

    expect(faixa(w).exists()).toBe(false);
  });

  it('respondeu Não e outra pessoa marcou depois: o Desfazer some, para não apagar a marca dela', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    gravou('interessado');
    await tocar(w, NAO);
    expect(w.find('[data-desfazer]').exists()).toBe(true);

    loja.dados.contatos = {
      [contactId]: { id: contactId, name: 'Ana', relacao: 'parceiro' },
    };
    await flushPromises();
    expect(faixa(w).exists()).toBe(false);
  });

  it.each([
    [
      'no painel',
      () => emitter.emit(RELACAO_MUDOU, { contactId, origem: 'painel' }),
    ],
    [
      'por outra pessoa',
      () => {
        loja.dados.contatos = {
          [contactId]: { id: contactId, name: 'Ana', relacao: 'proxima' },
        };
      },
    ],
  ])(
    'a relação mudou %s com a primeira leitura a caminho: a resposta velha não vale',
    async (_caso, mudar) => {
      let responder;
      CrmContatoRelacaoAPI.show.mockReturnValueOnce(
        new Promise(resolve => {
          responder = resolve;
        })
      );
      const w = montar();
      await flushPromises();
      perguntar(false);
      mudar();
      responder({ data: { perguntar: true } });
      await flushPromises();

      expect(CrmContatoRelacaoAPI.show).toHaveBeenCalledTimes(2);
      expect(faixa(w).exists()).toBe(false);
    }
  );

  it.each([
    ['outra pessoa respondeu o mesmo junto comigo', { id: 8 }, 5, false],
    ['marquei de novo em outra aba', { id: 7 }, 9, false],
    ['a marca continua minha', { id: 7 }, 5, true],
  ])(
    'a confirmação confere quem marcou e quando: %s',
    async (_c, marcadaPor, marcadaEm, continua) => {
      perguntar(true);
      const w = montar();
      await flushPromises();
      CrmContatoRelacaoAPI.update.mockResolvedValueOnce({
        data: { relacao: 'proxima', marcadaEm: 5 },
      });
      CrmContatoRelacaoAPI.show.mockResolvedValue({
        data: {
          relacao: 'proxima',
          marcadaPor,
          marcadaEm,
          perguntar: false,
          caixasComAgente: [5],
        },
      });
      await tocar(w, SIM);
      loja.dados.contatos = {
        [contactId]: {
          id: contactId,
          name: 'Ana',
          relacao: 'proxima',
          relacao_marcada_em: marcadaEm,
        },
      };
      await flushPromises();

      expect(faixa(w).exists()).toBe(continua);
    }
  );

  it('não salvou: o aviso fica mesmo quando o contato se atualiza', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    CrmContatoRelacaoAPI.update.mockRejectedValue(new Error('sem rede'));
    await tocar(w, SIM);
    await flushPromises();
    // O mesmo contato de novo não relê nada; e a releitura, com a pergunta de pé, não apaga o aviso.
    const ana = { id: contactId, name: 'Ana', relacao: 'interessado' };
    loja.dados.contatos = { [contactId]: ana };
    await flushPromises();
    expect(CrmContatoRelacaoAPI.show).toHaveBeenCalledTimes(1);
    loja.dados.contatos = { [contactId]: { ...ana, relacao_marcada_em: 5 } };
    await flushPromises();

    expect(CrmContatoRelacaoAPI.show).toHaveBeenCalledTimes(2);
    expect(w.find('[data-erro]').exists()).toBe(true);
  });

  it('outra pessoa respondeu "Não" com a primeira leitura a caminho: não pergunta', async () => {
    let responder;
    CrmContatoRelacaoAPI.show.mockReturnValueOnce(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const w = montar();
    perguntar(false);
    loja.dados.contatos = {
      [contactId]: {
        id: contactId,
        name: 'Ana',
        relacao: 'interessado',
        relacao_marcada_em: 5,
      },
    };
    await flushPromises();
    responder({ data: { perguntar: true } });
    await flushPromises();

    expect(faixa(w).exists()).toBe(false);
  });

  it('outra pessoa marcou antes do Desfazer: vale a marca dela, e a faixa sai', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    gravou('proxima');
    await tocar(w, SIM);
    CrmContatoRelacaoAPI.update.mockResolvedValueOnce({
      data: { relacao: 'proxima', perguntar: false },
    });
    await tocar(w, '[data-desfazer]');

    expect(faixa(w).exists()).toBe(false);
  });

  it('a conta deixou de seguir a pessoa antes do Desfazer: desfaz, e a pergunta não volta', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    gravou('proxima');
    await tocar(w, SIM);
    CrmContatoRelacaoAPI.update.mockResolvedValueOnce({
      data: { relacao: 'interessado', marcadaEm: null, perguntar: false },
    });
    await tocar(w, '[data-desfazer]');

    expect(faixa(w).exists()).toBe(false);
    expect(loja.dados.contatos[contactId].relacao).toBe('interessado');
  });

  it('outra pessoa marcou e a releitura falhou: a pergunta velha não fica', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    CrmContatoRelacaoAPI.show.mockRejectedValue(new Error('sem rede'));
    loja.dados.contatos = {
      [contactId]: { id: contactId, name: 'Ana', relacao: 'parceiro' },
    };
    await flushPromises();

    expect(faixa(w).exists()).toBe(false);
  });

  it('o contato chegou à tela já marcado, com a leitura a caminho: não pergunta', async () => {
    let responder;
    CrmContatoRelacaoAPI.show.mockReturnValueOnce(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const w = montar('administrator', null, {});
    perguntar(false);
    loja.dados.contatos = {
      [contactId]: { id: contactId, name: 'Ana', relacao: 'proxima' },
    };
    await flushPromises();
    responder({ data: { perguntar: true } });
    await flushPromises();

    expect(faixa(w).exists()).toBe(false);
  });

  it('outra pessoa marcou: a pergunta some até o servidor confirmar que ainda vale', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    let responder;
    CrmContatoRelacaoAPI.show.mockReturnValueOnce(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    const ana = { id: contactId, name: 'Ana', relacao: 'interessado' };
    loja.dados.contatos = { [contactId]: { ...ana, relacao_marcada_em: 5 } };
    await flushPromises();
    expect(faixa(w).exists()).toBe(false);
    responder({ data: { perguntar: true } });
    await flushPromises();
    expect(faixa(w).attributes('data-estado')).toBe('pergunta');
  });

  it('outra pessoa marcou durante a minha gravação: vale a marca dela', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    let gravei;
    CrmContatoRelacaoAPI.update.mockReturnValueOnce(
      new Promise(resolve => {
        gravei = resolve;
      })
    );
    await tocar(w, SIM);
    const dela = {
      id: contactId,
      name: 'Ana',
      relacao: 'parceiro',
      relacao_marcada_em: 5,
    };
    loja.dados.contatos = { [contactId]: dela };
    await flushPromises();
    gravei({ data: { relacao: 'proxima' } });
    await flushPromises();

    expect(faixa(w).exists()).toBe(false);
    expect(loja.dados.contatos[contactId]).toEqual(dela);
  });

  describe('a confirmação não promete resposta da IA que não vem', () => {
    const com = (assignee, tipo = 'User', atributos = {}) => ({
      inbox_id: 5,
      meta: { assignee, assignee_type: tipo },
      additional_attributes: atributos,
    });
    const IA = { id: 3, name: 'Clara' };
    const COM_IA = com(IA, 'AgentBot');
    const COM_VOCE = com({ id: 7, name: 'Bia' });
    const COM_MARINA = com({ id: 8, name: 'Marina' });
    const ESPERANDO = com(IA, 'AgentBot', {
      bot_handoff_waiting_since: '2026-12-22T12:00:00Z',
    });
    const DA_IA =
      'Conversa pessoal fica com você. Se for sobre a empresa, a IA responde.';
    const apoio = w => w.find('[data-apoio]');
    const responder = async (conversa, seletor, relacao, caixas) => {
      perguntar(true, caixas);
      const w = montar('administrator', conversa);
      await flushPromises();
      gravou(relacao);
      await tocar(w, seletor);
      return w;
    };

    it.each([
      ['com a IA', COM_IA, DA_IA],
      ['com você', COM_VOCE, ''],
      ['com outra pessoa', COM_MARINA, ''],
      ['esperando a equipe', ESPERANDO, ''],
    ])('Sim, %s', async (_c, conversa, frase) => {
      const w = await responder(conversa, SIM, 'proxima');
      expect(faixa(w).text()).toContain('Ana é pessoa próxima.');
      expect(apoio(w).exists()).toBe(Boolean(frase));
      if (frase) expect(apoio(w).text()).toBe(frase);
    });

    it.each([
      ['com a IA', COM_IA, true],
      ['com você', COM_VOCE, false],
      ['com outra pessoa', COM_MARINA, false],
      ['esperando a equipe', ESPERANDO, false],
    ])('Não, %s', async (_c, conversa, diz) => {
      const w = await responder(conversa, NAO, 'interessado');
      expect(faixa(w).text()).toContain('Nada muda com Ana.');
      expect(apoio(w).exists()).toBe(diz);
    });

    it.each([
      [
        'com agente',
        [5],
        'Família, amigo ou sócio. Se for, a conversa pessoal fica com você e a IA só responde sobre a empresa.',
      ],
      ['sem agente', [], 'Família, amigo ou sócio.'],
    ])('a pergunta, %s na caixa', async (_c, caixas, frase) => {
      perguntar(true, caixas);
      const w = montar('administrator', COM_IA);
      await flushPromises();
      expect(apoio(w).text()).toBe(frase);
    });

    it.each([
      ['com um robô de fora', COM_IA],
      ['com você', COM_VOCE],
      ['ninguém', com(null)],
    ])('sem agente, só a confirmação: %s', async (_c, conversa) => {
      const sim = await responder(conversa, SIM, 'proxima', [6]);
      expect(faixa(sim).text()).toContain('Ana é pessoa próxima.');
      expect(apoio(sim).exists()).toBe(false);

      const nao = await responder(conversa, NAO, 'interessado', []);
      expect(faixa(nao).text()).toContain('Nada muda com Ana.');
      expect(apoio(nao).exists()).toBe(false);
    });

    it.each([
      ['com você', COM_VOCE, [5]],
      ['sem agente na caixa', COM_IA, []],
    ])(
      'não desfez o "Não", %s: diz o que continua valendo e tenta de novo',
      async (_c, conversa, caixas) => {
        const w = await responder(conversa, NAO, 'interessado', caixas);
        naoGravou();
        await tocar(w, '[data-desfazer]');

        expect(faixa(w).text()).toContain('Não deu para desfazer.');
        expect(apoio(w).text()).toBe('Nada mudou com Ana.');
        expect(w.find('[data-desfazer]').text()).toBe('Tentar de novo');
      }
    );

    it('a conversa mudou de mão com a faixa aberta: o texto acompanha', async () => {
      const w = await responder(COM_IA, SIM, 'proxima');
      expect(apoio(w).text()).toBe(DA_IA);
      await w.setProps({ conversa: COM_MARINA });
      expect(apoio(w).exists()).toBe(false);
      await w.setProps({ conversa: COM_IA });
      expect(apoio(w).text()).toBe(DA_IA);
    });
  });

  it('tocou duas vezes: o segundo toque não desfaz, nem responde de novo', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    gravou('proxima');
    await tocar(w, SIM);
    await tocarDeNovo(w, '[data-desfazer]');
    expect(CrmContatoRelacaoAPI.update).toHaveBeenCalledTimes(1);
    expect(faixa(w).attributes('data-estado')).toBe('sim');

    gravou('interessado');
    await tocar(w, '[data-desfazer]');
    await tocarDeNovo(w, SIM);
    expect(CrmContatoRelacaoAPI.update).toHaveBeenCalledTimes(2);
    expect(faixa(w).attributes('data-estado')).toBe('pergunta');
  });

  it('Desfazer deixa a pergunta de pé, com o foco nela, sem ler de novo', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    const chegou = (relacao, quando) => {
      loja.dados.contatos = {
        [contactId]: {
          ...loja.dados.contatos[contactId],
          relacao,
          relacao_marcada_em: quando,
        },
      };
    };
    gravou('proxima');
    await tocar(w, SIM);
    chegou('proxima', 1800000000);
    await flushPromises();
    const lidas = CrmContatoRelacaoAPI.show.mock.calls.length;

    CrmContatoRelacaoAPI.show.mockRejectedValue(new Error('sem rede'));
    gravou('interessado', null);
    await tocar(w, '[data-desfazer]');
    chegou('interessado', null);
    await flushPromises();

    expect(faixa(w).attributes('data-estado')).toBe('pergunta');
    expect(document.activeElement).toBe(faixa(w).element);
    expect(CrmContatoRelacaoAPI.show).toHaveBeenCalledTimes(lidas);
  });

  it('fechou depois de não desfazer: a pergunta que volta vem sem aviso de falha', async () => {
    perguntar(true);
    const w = montar();
    await flushPromises();
    gravou('proxima');
    await tocar(w, SIM);
    naoGravou();
    await tocar(w, '[data-desfazer]');
    await tocar(w, '[data-fechar]');
    emitter.emit(RELACAO_MUDOU, { contactId, origem: 'painel' });
    await flushPromises();

    expect(faixa(w).attributes('data-estado')).toBe('pergunta');
    expect(w.find('[data-erro]').exists()).toBe(false);
  });

  it('outra pessoa respondeu e desfez: a pergunta volta, menos para quem tocou em Agora não', async () => {
    const chegou = async (relacao, quando) => {
      perguntar(!quando);
      loja.dados.contatos = {
        [contactId]: {
          id: contactId,
          name: 'Ana',
          relacao,
          relacao_marcada_em: quando,
        },
      };
      await flushPromises();
    };
    perguntar(true);
    const w = montar();
    await flushPromises();
    await chegou('proxima', 1800000000);
    expect(faixa(w).exists()).toBe(false);
    await chegou('interessado', null);
    expect(faixa(w).attributes('data-estado')).toBe('pergunta');

    await tocar(w, '[data-fechar]');
    await chegou('proxima', 1800000100);
    await chegou('interessado', null);
    expect(faixa(w).exists()).toBe(false);
  });
});
