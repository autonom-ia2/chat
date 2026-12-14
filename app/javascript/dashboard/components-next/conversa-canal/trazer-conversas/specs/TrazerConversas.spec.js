// #3326 — trazer as conversas do período desconectado: cada situação, o que vai no pedido e quando a tela consulta.
import { flushPromises, mount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import ptBR from 'dashboard/i18n/locale/pt_BR/conversaCanal.json';
import ChoiceSelect from 'dashboard/components-next/choice-select/ChoiceSelect.vue';
import CampoDeData from 'dashboard/routes/dashboard/campaigns/metaAds/components/CampoDeData.vue';
import CheckCard from 'dashboard/components-next/check-card/CheckCard.vue';
import TrazerConversas from '../TrazerConversas.vue';

vi.mock('dashboard/api/wahaInbox', () => ({
  default: { trazida: vi.fn(), trazer: vi.fn(), continuar: vi.fn() },
}));

withFullI18n('pt_BR');

const TEXTO = ptBR.CONVERSA_CANAL.TRAZER_CONVERSAS;
const AGORA = '2026-12-03T15:00:00-03:00';
const epoch = texto => Date.parse(texto) / 1000;
const QUEDA = {
  de: epoch('2026-11-17T14:05:00-03:00'),
  ate: epoch('2026-12-03T14:18:00-03:00'),
};
const funcao = extras => ({
  disponivel: true,
  recebe_grupos: false,
  queda: null,
  trazida: null,
  ...extras,
});
const trazida = (situacao, extras) => ({
  ...QUEDA,
  situacao,
  chegou_em: null,
  grupos: false,
  recente: true,
  trazidas: 0,
  ja_existiam: 0,
  falharam: 0,
  sem_resposta: 0,
  sem_arquivo: 0,
  ...extras,
});

let escondida = false;
let wrapper;
const responde = dados =>
  WahaInboxAPI.trazida.mockResolvedValue({ data: dados });
const montar = async (props = {}) => {
  wrapper = mount(TrazerConversas, {
    props: { inbox: { id: 5, name: 'Vendas Centro' }, ...props },
    slots: { default: '<div data-sempre />' },
    attachTo: document.body,
    global: {
      plugins: [
        createStore({
          getters: {
            getCurrentAccountId: () => 1,
            'accounts/getAccount': () => () => ({
              settings: { reporting_timezone: 'America/Sao_Paulo' },
            }),
          },
        }),
      ],
    },
  });
  await flushPromises();
};
const abrir = async (dados, props) => {
  responde(dados);
  await montar(props);
};
const botao = texto => wrapper.findAll('button').find(b => b.text() === texto);
const tocar = async texto => {
  await botao(texto).trigger('click');
  await flushPromises();
};
const titulo = () => wrapper.find('h3').text();
const passar = async ms => {
  await vi.advanceTimersByTimeAsync(ms);
  await flushPromises();
};
const recusa = status =>
  Object.assign(new Error('recusado'), { response: { status } });

beforeEach(() => {
  vi.useFakeTimers({ now: new Date(AGORA) });
  escondida = false;
  vi.spyOn(document, 'hidden', 'get').mockImplementation(() => escondida);
});
afterEach(() => {
  wrapper.unmount();
  vi.useRealTimers();
  vi.restoreAllMocks();
});

describe('sem a função', () => {
  it('o motor não declara: a aba é a de sempre, e nada mais é consultado', async () => {
    await abrir(funcao({ disponivel: false }), { acabouDeVoltar: true });
    await passar(120000);

    expect(wrapper.html()).toContain('data-sempre');
    expect(wrapper.find('[data-trazer]').exists()).toBe(false);
    expect(wrapper.find('button').exists()).toBe(false);
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(1);
  });

  it('a consulta falhou: a aba é a de sempre', async () => {
    WahaInboxAPI.trazida.mockRejectedValue(recusa(500));
    await montar();
    await passar(120000);

    expect(wrapper.html()).toContain('data-sempre');
    expect(wrapper.find('[data-trazer]').exists()).toBe(false);
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(1);
  });
});

describe('o que a aba oferece', () => {
  it('acabou de voltar de uma queda: convida, e "Agora não" deixa a seção na aba', async () => {
    await abrir(funcao({ queda: QUEDA }), { acabouDeVoltar: true });

    expect(titulo()).toBe(TEXTO.CONVITE.TITULO);
    expect(wrapper.text()).toContain('de 17 de novembro a 3 de dezembro');
    await tocar(TEXTO.CONVITE.AGORA_NAO);

    expect(wrapper.html()).toContain('data-sempre');
    expect(titulo()).toBe(TEXTO.SECAO.TITULO);
  });

  it('com queda: vai direto à confirmação, e o pedido é o da queda', async () => {
    await abrir(funcao({ queda: QUEDA }), { acabouDeVoltar: true });
    WahaInboxAPI.trazer.mockResolvedValue({
      data: funcao({ trazida: trazida('fila') }),
    });
    await tocar(TEXTO.CONVITE.TRAZER);

    expect(titulo()).toBe(
      'Trazer as conversas de 17 de novembro a 3 de dezembro?'
    );
    [
      TEXTO.CONFIRMA.NENHUM_CLIENTE,
      TEXTO.CONFIRMA.NINGUEM,
      TEXTO.CONFIRMA.DATA,
      TEXTO.CONFIRMA.SEM_GRUPOS,
      TEXTO.CONFIRMA.ARQUIVO_GRANDE,
    ].forEach(frase => expect(wrapper.text()).toContain(frase));
    expect(TEXTO.CONFIRMA.ARQUIVO_GRANDE).toContain('40 MB');

    await tocar(TEXTO.CONFIRMA.TRAZER);
    expect(WahaInboxAPI.trazer).toHaveBeenCalledWith(5, {
      periodo: 'queda',
      dia: '',
      grupos: false,
    });
    expect(titulo()).toBe(TEXTO.ANDAMENTO.FILA);
  });

  it('sem queda registrada: nenhum período vem escolhido', async () => {
    await abrir(funcao());
    await tocar(TEXTO.SECAO.BOTAO);

    expect(titulo()).toBe(TEXTO.ESCOLHA.TITULO);
    const campo = wrapper.findComponent(ChoiceSelect);
    expect(campo.props('modelValue')).toBe('');
    expect(campo.props('options').map(({ value }) => value)).toEqual([
      '7',
      '30',
      'dia',
    ]);
    expect(botao(TEXTO.ESCOLHA.CONTINUAR).element.disabled).toBe(true);

    await campo.vm.$emit('update:modelValue', '7');
    await flushPromises();
    expect(botao(TEXTO.ESCOLHA.CONTINUAR).element.disabled).toBe(false);
    expect(wrapper.text()).toContain('De 26 de novembro até agora.');
  });

  it('"Desde um dia" vai de 90 dias atrás até hoje, e o dia escolhido vai no pedido', async () => {
    await abrir(funcao());
    await tocar(TEXTO.SECAO.BOTAO);
    await wrapper
      .findComponent(ChoiceSelect)
      .vm.$emit('update:modelValue', 'dia');
    await flushPromises();

    const campo = wrapper.findComponent(CampoDeData);
    expect(campo.props()).toMatchObject({
      min: '2026-09-04',
      max: '2026-12-03',
    });
    expect(botao(TEXTO.ESCOLHA.CONTINUAR).element.disabled).toBe(true);

    await campo.vm.$emit('update:modelValue', '2026-12-01');
    await flushPromises();
    await tocar(TEXTO.ESCOLHA.CONTINUAR);
    expect(titulo()).toBe('Trazer as conversas de 1º de dezembro até agora?');

    WahaInboxAPI.trazer.mockResolvedValue({
      data: funcao({ trazida: trazida('fila') }),
    });
    await tocar(TEXTO.CONFIRMA.TRAZER);
    expect(WahaInboxAPI.trazer).toHaveBeenCalledWith(5, {
      periodo: 'dia',
      dia: '2026-12-01',
      grupos: false,
    });
  });

  it('"Incluir grupos" só aparece em caixa que recebe grupos, e vem desligado', async () => {
    await abrir(funcao());
    await tocar(TEXTO.SECAO.BOTAO);
    expect(wrapper.findComponent(CheckCard).exists()).toBe(false);
    wrapper.unmount();

    await abrir(funcao({ recebe_grupos: true }));
    await tocar(TEXTO.SECAO.BOTAO);
    expect(wrapper.findComponent(CheckCard).props('modelValue')).toBe(false);
  });
});

describe('o pedido que não deu certo', () => {
  it('a pessoa fica na confirmação, com a mensagem', async () => {
    await abrir(funcao({ queda: QUEDA }));
    WahaInboxAPI.trazer.mockRejectedValue(recusa(500));
    await tocar(TEXTO.SECAO.BOTAO);
    await tocar(TEXTO.CONFIRMA.TRAZER);

    expect(wrapper.find('[data-trazer="confirma"]').exists()).toBe(true);
    expect(wrapper.find('[role="alert"]').text()).toContain(
      TEXTO.CONFIRMA.NAO_DEU
    );
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(1);
  });

  it('outra pessoa já trouxe esse período: mostra o resultado dela', async () => {
    await abrir(funcao({ queda: QUEDA }));
    WahaInboxAPI.trazer.mockRejectedValue(recusa(422));
    await tocar(TEXTO.SECAO.BOTAO);
    responde(funcao({ trazida: trazida('pronta', { trazidas: 3 }) }));
    await tocar(TEXTO.CONFIRMA.TRAZER);

    expect(titulo()).toBe(TEXTO.PRONTO.TITULO);
  });

  it('a caixa caiu: a aba volta a ser a de sempre', async () => {
    await abrir(funcao({ queda: QUEDA }));
    WahaInboxAPI.trazer.mockRejectedValue(recusa(422));
    await tocar(TEXTO.SECAO.BOTAO);
    responde(funcao({ disponivel: false }));
    await tocar(TEXTO.CONFIRMA.TRAZER);

    expect(wrapper.find('[data-trazer]').exists()).toBe(false);
  });
});

describe('cada situação, com uma ação principal', () => {
  const chegou = { chegou_em: epoch('2026-11-26T18:00:00-03:00') };

  it.each([
    ['na fila', trazida('fila'), TEXTO.ANDAMENTO.FILA, TEXTO.PRONTO.VER],
    [
      'trazendo',
      trazida('trazendo', { ...chegou, trazidas: 2418 }),
      TEXTO.ANDAMENTO.TITULO,
      TEXTO.PRONTO.VER,
    ],
    [
      'pronta',
      trazida('pronta', { trazidas: 4863, falharam: 3 }),
      TEXTO.PRONTO.TITULO,
      TEXTO.PRONTO.VER,
    ],
    [
      'pronta, sem nada novo',
      trazida('pronta', { ja_existiam: 50 }),
      TEXTO.PRONTO.NADA,
      TEXTO.PRONTO.VER,
    ],
    [
      'pronta, só com falhas',
      trazida('pronta', { falharam: 214 }),
      TEXTO.FALHA.TITULO,
      TEXTO.FALHA.TENTAR,
    ],
    [
      'parou com mensagens trazidas',
      trazida('parou', { ...chegou, trazidas: 2418 }),
      TEXTO.FALHA.PAROU,
      TEXTO.FALHA.CONTINUAR,
    ],
    [
      'parou sem trazer nada',
      trazida('parou'),
      TEXTO.FALHA.TITULO,
      TEXTO.FALHA.TENTAR,
    ],
    [
      'falhou sem trazer nada',
      trazida('falhou'),
      TEXTO.FALHA.TITULO,
      TEXTO.FALHA.TENTAR,
    ],
    [
      'falhou depois de trazer',
      trazida('falhou', { ...chegou, trazidas: 2418 }),
      TEXTO.FALHA.PAROU,
      TEXTO.FALHA.CONTINUAR,
    ],
  ])('%s', async (_, ultima, esperado, acao) => {
    await abrir(funcao({ trazida: ultima }));

    expect(titulo()).toBe(esperado);
    expect(wrapper.findAll('button')[0].text()).toBe(acao);
    expect(wrapper.html()).not.toContain('data-sempre');
  });

  it('os números do fim', async () => {
    await abrir(
      funcao({
        trazida: trazida('pronta', {
          trazidas: 4863,
          ja_existiam: 112,
          falharam: 3,
          sem_resposta: 1,
          sem_arquivo: 27,
        }),
      })
    );

    expect(wrapper.findAll('dd').map(item => item.text())).toEqual([
      '4.863',
      '112',
      '3',
    ]);
    expect(wrapper.text()).toContain('1 cliente ainda espera resposta.');
    expect(wrapper.text()).toContain(
      '27 fotos, vídeos ou áudios não baixaram.'
    );
  });

  it('trouxe só uma parte da queda: o resultado aparece mesmo assim', async () => {
    await abrir(
      funcao({ queda: QUEDA, trazida: trazida('pronta', { trazidas: 3 }) })
    );
    expect(titulo()).toBe(TEXTO.PRONTO.TITULO);
  });

  it('caiu de novo depois da última vez: o resultado antigo dá lugar ao convite', async () => {
    const ultima = trazida('pronta', { trazidas: 3, recente: false });
    await abrir(funcao({ queda: QUEDA, trazida: ultima }), {
      acabouDeVoltar: true,
    });
    expect(titulo()).toBe(TEXTO.CONVITE.TITULO);
  });

  it('resultado antigo, sem queda a trazer: a aba é a de sempre, com a seção', async () => {
    await abrir(
      funcao({
        trazida: trazida('pronta', {
          trazidas: 3,
          sem_resposta: 9,
          recente: false,
        }),
      }),
      { acabouDeVoltar: true }
    );
    expect(wrapper.html()).toContain('data-sempre');
    expect(titulo()).toBe(TEXTO.SECAO.TITULO);
    expect(wrapper.text()).not.toContain('esperam resposta');
  });

  it('depois de um resultado antigo, trazer pela seção não traz nada escolhido, nem os grupos', async () => {
    await abrir(
      funcao({
        recebe_grupos: true,
        trazida: trazida('pronta', {
          trazidas: 3,
          grupos: true,
          recente: false,
        }),
      })
    );
    await tocar(TEXTO.SECAO.BOTAO);

    expect(titulo()).toBe(TEXTO.ESCOLHA.TITULO);
    expect(wrapper.findComponent(ChoiceSelect).props('modelValue')).toBe('');
    expect(wrapper.findComponent(CheckCard).props('modelValue')).toBe(false);
  });

  it.each([
    ['falhou antiga, sem nada trazido', 'falhou', 0, TEXTO.CONVITE.TITULO],
    ['parou com mensagens trazidas', 'parou', 9, TEXTO.FALHA.PAROU],
  ])(
    'caiu de novo depois de uma que não chegou ao fim: %s',
    async (_, situacao, trazidas, esperado) => {
      const ultima = trazida(situacao, {
        trazidas,
        recente: false,
        chegou_em: QUEDA.de,
      });
      await abrir(funcao({ queda: QUEDA, trazida: ultima }), {
        acabouDeVoltar: true,
      });
      expect(titulo()).toBe(esperado);
    }
  );

  // O prazo (3 dias, ou até a caixa cair e voltar) é do servidor: chega como `recente`.
  describe('a falha sem mensagens tem o mesmo prazo do resultado', () => {
    it.each(['falhou', 'parou'])(
      '%s há menos de 3 dias, sem queda registrada: a falha aparece',
      async situacao => {
        await abrir(funcao({ trazida: trazida(situacao) }));
        expect(titulo()).toBe(TEXTO.FALHA.TITULO);
        expect(wrapper.html()).not.toContain('data-sempre');
      }
    );

    it.each(['falhou', 'parou'])(
      '%s há mais de 3 dias, sem queda registrada: a aba é a de sempre, com a seção',
      async situacao => {
        await abrir(funcao({ trazida: trazida(situacao, { recente: false }) }));
        expect(wrapper.html()).toContain('data-sempre');
        expect(titulo()).toBe(TEXTO.SECAO.TITULO);
        expect(wrapper.text()).not.toContain(TEXTO.FALHA.TITULO);
      }
    );

    it('a caixa caiu e voltou depois da falha: a seção oferece a queda nova', async () => {
      await abrir(
        funcao({
          queda: QUEDA,
          trazida: trazida('falhou', { recente: false }),
        })
      );
      expect(wrapper.html()).toContain('data-sempre');
      expect(titulo()).toBe(TEXTO.SECAO.TITULO);
      expect(botao(TEXTO.SECAO.BOTAO).exists()).toBe(true);
      expect(wrapper.text()).not.toContain(TEXTO.FALHA.TITULO);
    });

    it('"Paramos no meio" continua aparecendo depois de 3 dias', async () => {
      await abrir(
        funcao({
          trazida: trazida('parou', {
            chegou_em: QUEDA.de,
            trazidas: 9,
            recente: false,
          }),
        })
      );
      expect(titulo()).toBe(TEXTO.FALHA.PAROU);
    });
  });

  it('continua de onde parou', async () => {
    await abrir(
      funcao({ trazida: trazida('parou', { ...chegou, trazidas: 9 }) })
    );
    WahaInboxAPI.continuar.mockResolvedValue({
      data: funcao({ trazida: trazida('fila', { trazidas: 9 }) }),
    });
    await tocar(TEXTO.FALHA.CONTINUAR);

    expect(WahaInboxAPI.continuar).toHaveBeenCalledWith(5);
    expect(titulo()).toBe(TEXTO.ANDAMENTO.FILA);
  });

  it('chegou ao fim só com falhas: "Tentar de novo" pede o mesmo período, com os grupos de antes', async () => {
    await abrir(
      funcao({ trazida: trazida('pronta', { falharam: 214, grupos: true }) })
    );
    WahaInboxAPI.trazer.mockResolvedValue({
      data: funcao({ trazida: trazida('fila') }),
    });
    await tocar(TEXTO.FALHA.TENTAR);

    expect(WahaInboxAPI.continuar).not.toHaveBeenCalled();
    expect(WahaInboxAPI.trazer).toHaveBeenCalledWith(5, {
      periodo: 'anterior',
      grupos: true,
    });
  });

  it('"Trazer de novo" já vem com o período de antes', async () => {
    await abrir(funcao({ trazida: trazida('pronta', { trazidas: 3 }) }));
    await tocar(TEXTO.PRONTO.DE_NOVO);
    expect(titulo()).toBe(
      'Trazer as conversas de 17 de novembro a 3 de dezembro?'
    );
  });

  it('o período de antes tem mais de 90 dias: não é oferecido, e a pessoa escolhe outro', async () => {
    const antiga = {
      de: epoch('2026-08-01T10:00:00-03:00'),
      ate: epoch('2026-08-20T10:00:00-03:00'),
    };
    await abrir(
      funcao({ trazida: trazida('pronta', { ...antiga, trazidas: 3 }) })
    );
    await tocar(TEXTO.PRONTO.DE_NOVO);

    expect(titulo()).toBe(TEXTO.ESCOLHA.TITULO);
    expect(wrapper.findComponent(ChoiceSelect).props('modelValue')).toBe('');
  });

  it('o período de antes começou há mais de 90 dias: a tela mostra só o que dá para trazer', async () => {
    const cortada = {
      de: epoch('2026-08-01T10:00:00-03:00'),
      ate: epoch('2026-09-20T10:00:00-03:00'),
    };
    await abrir(
      funcao({ trazida: trazida('pronta', { ...cortada, trazidas: 3 }) })
    );
    await tocar(TEXTO.PRONTO.DE_NOVO);
    expect(titulo()).toBe(
      'Trazer as conversas de 4 de setembro a 20 de setembro?'
    );
  });
});

describe('quando a tela consulta', () => {
  const andando = funcao({ trazida: trazida('trazendo', { trazidas: 1 }) });

  it('trazendo: a cada 5 segundos, até terminar', async () => {
    await abrir(andando);
    await passar(5000);
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(2);

    responde(funcao({ trazida: trazida('pronta', { trazidas: 9 }) }));
    await passar(5000);
    expect(titulo()).toBe(TEXTO.PRONTO.TITULO);

    await passar(120000);
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(3);
  });

  it('na fila: a cada 20 segundos', async () => {
    await abrir(funcao({ trazida: trazida('fila') }));
    await passar(19000);
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(1);
    await passar(1000);
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(2);
  });

  it('o servidor demora: nunca duas ao mesmo tempo', async () => {
    await abrir(andando);
    let responder;
    WahaInboxAPI.trazida.mockReturnValue(
      new Promise(resolve => {
        responder = resolve;
      })
    );
    await passar(60000);
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(2);

    responder({ data: andando });
    await passar(5000);
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(3);
  });

  it('uma consulta falhou: fica o que havia, e a próxima acontece', async () => {
    await abrir(andando);
    WahaInboxAPI.trazida.mockRejectedValueOnce(recusa(502));
    await passar(5000);
    expect(titulo()).toBe(TEXTO.ANDAMENTO.TITULO);
    await passar(5000);
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(3);
  });

  it('com a aba do navegador escondida, não consulta; ao voltar, consulta', async () => {
    await abrir(andando);
    escondida = true;
    await passar(60000);
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(1);

    escondida = false;
    await passar(5000);
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(2);
  });

  it('a caixa some por um instante no meio do trabalho: fica o andamento, e a tela continua acompanhando', async () => {
    await abrir(andando);
    responde(funcao({ disponivel: false }));
    await passar(5000);
    expect(titulo()).toBe(TEXTO.ANDAMENTO.TITULO);

    responde(funcao({ trazida: trazida('pronta', { trazidas: 9 }) }));
    await passar(19000);
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(2);
    await passar(1000);
    expect(titulo()).toBe(TEXTO.PRONTO.TITULO);
  });

  it('a pessoa saiu da tela: não consulta mais', async () => {
    await abrir(andando);
    wrapper.unmount();
    await passar(60000);
    expect(WahaInboxAPI.trazida).toHaveBeenCalledTimes(1);
  });
});
