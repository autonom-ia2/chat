import { ref } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import GavetaLigacoes from '../../components/pagina/GavetaLigacoes.vue';

// #3530 — a gaveta das ligações sem a chave "atende: Sim/Não": as escolhas de horário dizem tudo. "Não atende" no
// horário e fora dele grava `inbound: false`; a regra gravada com `inbound: false` abre com "Não atende" marcado.
const gravar = vi.fn(async () => ({}));
// #3845: quem não pode colocar a chave (a equipe) também abre a gaveta.
const permissoes = vi.hoisted(() => ({ chave: true }));
vi.mock('vue-router', () => ({
  useRouter: () => ({ resolve: () => ({ href: '/app/quem-recebe' }) }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ installationName: ref('Hub2You') }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ currentAccount: ref({ name: 'Vendas Centro' }) }),
}));
vi.mock('../../composables/usePermissoesDaJornada', () => ({
  usePermissoesDaJornada: () => ({
    podeColocarChave: ref(permissoes.chave),
    podeEscolherQuemRecebe: ref(true),
  }),
}));
vi.mock('../../composables/useLigacoesDoAgente', async importOriginal => ({
  ...(await importOriginal()),
  useCaminhosDasLigacoes: () => ({ colocarChave: vi.fn() }),
  useSalvarLigacoes: () => ({ salvando: ref(false), salvar: gravar }),
}));

const LIGACOES = {
  chave_propria: true,
  canal: { nome: 'WhatsApp Vendas Centro', com_horario: true },
};

const montar = (regra, canal = {}) =>
  mount(GavetaLigacoes, {
    props: {
      agente: { id: 7 },
      nome: 'Bia',
      ligacoes: { ...LIGACOES, regra, canal: { ...LIGACOES.canal, ...canal } },
    },
    global: {
      stubs: {
        AgenteGaveta: {
          template: '<div><slot /><slot name="rodape" /></div>',
        },
        AgenteBotao: {
          emits: ['click'],
          template:
            '<button v-bind="$attrs" @click="$emit(\'click\')"><slot /></button>',
        },
      },
    },
  });

const marcada = (wrapper, grupo) =>
  wrapper
    .findAll('[role="radiogroup"]')
    [grupo].find('[aria-checked="true"]')
    .text();

describe('GavetaLigacoes (#3530)', () => {
  beforeEach(() => gravar.mockClear());

  it('não tem a chave "atende: Sim/Não"; voz, saudação e privacidade estão sempre à vista', () => {
    const wrapper = montar(null);
    expect(wrapper.find('[role="switch"]').exists()).toBe(false);
    expect(wrapper.find('[data-saudacao]').exists()).toBe(true);
    expect(wrapper.find('[data-voz]').exists()).toBe(true);
  });

  // #3759: o contratado fala em nome da corretora que o contratou, não da conta.
  it('a saudação sugerida diz a empresa: a corretora no contratado, a conta nos demais', () => {
    const i18n = createI18n({
      legacy: false,
      locale: 'en',
      messages: {
        en: {
          AGENTS: {
            JORNADA: {
              PAGINA: {
                LIGACOES: {
                  GAVETA: {
                    SAUDACAO_PADRAO: '{empresa}, {nome} falando',
                    SAUDACAO_ANTIGA: '{nome}, de {empresa}',
                  },
                },
              },
            },
          },
        },
      },
    });
    const sugerida = agente =>
      mount(GavetaLigacoes, {
        props: { agente, nome: 'Bia', ligacoes: { ...LIGACOES, regra: null } },
        global: {
          plugins: [i18n],
          stubs: {
            AgenteGaveta: { template: '<div><slot /></div>' },
            AgenteBotao: true,
          },
        },
      })
        .find('[data-saudacao]')
        .attributes('placeholder');

    expect(sugerida({ id: 7 })).toBe('Vendas Centro, Bia falando');
    expect(
      sugerida({ id: 8, contratado: { nome_corretora: 'Corretora Exemplo' } })
    ).toBe('Corretora Exemplo, Bia falando');
  });

  // #3759: até o #3797 o contratado recebia a sugestão com o nome da conta, e quem salvou sem mexer gravou esse texto.
  it('a saudação antiga do contratado, com o nome da conta, aparece como a sugestão com a corretora', () => {
    const i18n = createI18n({
      legacy: false,
      locale: 'en',
      messages: {
        en: {
          AGENTS: {
            JORNADA: {
              PAGINA: {
                LIGACOES: {
                  GAVETA: {
                    SAUDACAO_PADRAO: '{empresa}, {nome} falando',
                    SAUDACAO_ANTIGA: '{nome}, de {empresa}',
                    SAUDACAO_SEM_EMPRESA: '{nome}.',
                    SEM_CORRETORA: 'Sem corretora: {acao}',
                    SEM_CORRETORA_ACAO: 'escrever',
                  },
                },
              },
            },
          },
        },
      },
    });
    const saudacao = (agente, greeting) =>
      mount(GavetaLigacoes, {
        props: {
          agente,
          nome: 'Bia',
          ligacoes: { ...LIGACOES, regra: { inbound: true, greeting } },
        },
        global: {
          plugins: [i18n],
          stubs: {
            AgenteGaveta: { template: '<div><slot /></div>' },
            AgenteBotao: true,
          },
        },
      }).find('[data-saudacao]').element.value;
    const bia = { id: 8, contratado: { nome_corretora: 'Corretora Exemplo' } };

    expect(saudacao(bia, 'Bia, de Vendas Centro')).toBe(
      'Corretora Exemplo, Bia falando'
    );
    expect(saudacao(bia, 'Bia,  de Vendas Centro')).toBe(
      'Corretora Exemplo, Bia falando'
    );
    expect(saudacao(bia, 'Bia, sua consultora, de Vendas Centro')).toBe(
      'Bia, sua consultora, de Vendas Centro'
    );
    expect(saudacao(bia, 'Oi, sou a Bia da Vendas Centro')).toBe(
      'Oi, sou a Bia da Vendas Centro'
    );
    // Sem o nome da corretora, a sugestão sem empresa: nunca a conta.
    expect(saudacao({ id: 9, contratado: {} }, 'Bia, de Vendas Centro')).toBe(
      'Bia.'
    );
    // O agente comum também: a sugestão antiga vira o padrão; o texto dele, não.
    expect(saudacao({ id: 7 }, 'Bia, de Vendas Centro')).toBe(
      'Vendas Centro, Bia falando'
    );
    expect(saudacao({ id: 7 }, 'Oi, sou a Bia da Vendas Centro')).toBe(
      'Oi, sou a Bia da Vendas Centro'
    );
  });

  // #3759: sem o nome da corretora, a gaveta diz como pôr o nome e o toque leva até o campo.
  it('o contratado sem o nome da corretora vê o caminho até o campo', async () => {
    const i18n = createI18n({
      legacy: false,
      locale: 'en',
      messages: {
        en: {
          AGENTS: {
            JORNADA: {
              PAGINA: {
                LIGACOES: {
                  GAVETA: {
                    PREPARANDO_TEXTO_SEM_CORRETORA: 'Falta a corretora',
                    SEM_CORRETORA_ACAO: 'escrever',
                    SEM_CORRETORA_DEPOIS: 'Depois de salvar, em {onde}',
                    SEM_CORRETORA_NO_RODAPE: 'Toque abaixo',
                    SALVAR_E_CORRETORA: 'Salvar e escrever',
                  },
                },
                BLOCO_JEITO: { TITULO: 'Jeito' },
              },
            },
          },
        },
      },
    });
    const gaveta = (agente, regra = { inbound: false }) =>
      mount(GavetaLigacoes, {
        props: {
          agente,
          nome: 'Bia',
          ligacoes: {
            ...LIGACOES,
            regra,
            pronta: false,
            falta:
              agente.contratado && !agente.contratado.nome_corretora?.trim()
                ? 'corretora'
                : 'preparo',
          },
        },
        global: {
          plugins: [i18n],
          stubs: {
            AgenteGaveta: {
              template: '<div><slot /><slot name="rodape" /></div>',
            },
            AgenteBotao: {
              emits: ['click'],
              template:
                '<button v-bind="$attrs" @click="$emit(\'click\')"><slot /></button>',
            },
          },
        },
      });

    // Sem atender ("Não atende" gravado): o quadro do topo diz o que falta e traz o toque.
    const semNome = gaveta({ id: 9, contratado: { nome_corretora: ' ' } });
    expect(semNome.find('[data-sem-corretora]').text()).toContain(
      'Falta a corretora'
    );
    await semNome.find('[data-ir-corretora]').trigger('click');
    expect(semNome.emitted('corretora')).toHaveLength(1);
    // Com algo mudado aqui, o caminho sem o toque: trocar de gaveta jogaria fora o que mudou.
    await semNome.find('[data-saudacao]').setValue('Oi, Bia aqui.');
    expect(semNome.find('[data-ir-corretora]').exists()).toBe(false);
    expect(semNome.find('[data-sem-corretora-depois]').text()).toBe(
      'Depois de salvar, em Jeito'
    );
    expect(
      gaveta({
        id: 8,
        contratado: { nome_corretora: 'Corretora Exemplo' },
      })
        .find('[data-sem-corretora]')
        .exists()
    ).toBe(false);
    expect(gaveta({ id: 7 }).find('[data-sem-corretora]').exists()).toBe(false);
  });

  // #3759: atendendo, trocar de gaveta antes de salvar jogaria fora a ativação: o Salvar grava e leva ao nome.
  it('sem o nome da corretora, o Salvar grava e depois leva ao campo do nome', async () => {
    gravar.mockClear();
    const wrapper = mount(GavetaLigacoes, {
      props: {
        agente: { id: 9, contratado: { nome_corretora: '' } },
        nome: 'Bia',
        ligacoes: {
          ...LIGACOES,
          regra: null,
          pronta: false,
          falta: 'corretora',
        },
      },
      global: {
        stubs: {
          AgenteGaveta: {
            template: '<div><slot /><slot name="rodape" /></div>',
          },
          AgenteBotao: {
            emits: ['click'],
            template:
              '<button v-bind="$attrs" @click="$emit(\'click\')"><slot /></button>',
          },
        },
      },
    });
    const G = 'AGENTS.JORNADA.PAGINA.LIGACOES.GAVETA';
    expect(wrapper.find('[data-ir-corretora]').exists()).toBe(false);
    expect(wrapper.get('[data-sem-corretora-rodape]').text()).toBe(
      `${G}.SEM_CORRETORA_NO_RODAPE`
    );
    expect(wrapper.get('[data-salvar]').text()).toBe(`${G}.SALVAR_E_CORRETORA`);
    await wrapper.get('[data-salvar]').trigger('click');
    await flushPromises();
    expect(gravar).toHaveBeenCalledTimes(1);
    expect(wrapper.emitted('corretora')).toHaveLength(1);
    expect(wrapper.emitted('fechar')).toBeUndefined();
  });

  it('"Não atende" no horário e fora dele grava inbound: false', async () => {
    const wrapper = montar({
      inbound: true,
      answer: { business_hours: 'now', outside: 'now', rings: 4 },
    });
    const grupos = wrapper.findAll('[role="radiogroup"]');
    await grupos[0].findAll('[role="radio"]')[0].trigger('click');
    await grupos[1].findAll('[role="radio"]')[0].trigger('click');
    await wrapper.get('[data-salvar]').trigger('click');
    await flushPromises();

    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({
        inbound: false,
        answer: expect.objectContaining({
          business_hours: 'never',
          outside: 'never',
        }),
      })
    );
  });

  it('a regra antiga com inbound: false abre com "Não atende" marcado nos dois', () => {
    const wrapper = montar({
      inbound: false,
      answer: { business_hours: 'after_rings', outside: 'now', rings: 4 },
    });
    const nunca = 'AGENTS.JORNADA.PAGINA.LIGACOES.GAVETA.NEVER_TITULO';
    expect(marcada(wrapper, 0)).toContain(nunca);
    expect(marcada(wrapper, 1)).toContain(nunca);
  });
});

// #3622 — a voz escolhida pela pessoa não "combina com o nome": a frase diz que foi ela.
// O i18n vazio dos testes não desenha os slots do I18nT: este mostra a chave e o link.
const I18N_T = {
  props: ['keypath'],
  template: '<p v-bind="$attrs">{{ keypath }}<slot name="acao" /></p>',
};

describe('GavetaLigacoes e a origem da voz (#3622)', () => {
  const montarComVoz = (origem, extra = { podeMudar: true }) =>
    mount(GavetaLigacoes, {
      props: {
        agente: { id: 7, voz: { genero: 'feminina', origem, aviso: null } },
        nome: 'Victor',
        ligacoes: { ...LIGACOES, voz: 'feminina', regra: null },
        ...extra,
      },
      global: {
        stubs: {
          AgenteGaveta: {
            template: '<div><slot /><slot name="rodape" /></div>',
          },
          I18nT: I18N_T,
        },
      },
    });
  const GAVETA = 'AGENTS.JORNADA.PAGINA.LIGACOES.GAVETA';

  it('voz que veio do nome: diz que combina com o nome', () => {
    const texto = montarComVoz('nome').get('[data-voz]').text();
    expect(texto).toContain(`${GAVETA}.VOZ_TEXTO`);
    expect(texto).not.toContain('VOZ_TEXTO_ESCOLHIDA');
  });

  it('voz escolhida pela pessoa: diz que foi ela', () => {
    expect(montarComVoz('pessoa').get('[data-voz]').text()).toContain(
      `${GAVETA}.VOZ_TEXTO_ESCOLHIDA`
    );
  });

  it('"Mudar conversando" na frase da voz é link quando a pessoa pode usá-lo', async () => {
    const wrapper = montarComVoz('nome', { podeMudar: true });
    await wrapper.get('[data-voz] [data-ir-mudar]').trigger('click');
    expect(wrapper.emitted('mudar')).toHaveLength(1);

    const semMudar = montarComVoz('nome', { podeMudar: false });
    expect(semMudar.find('[data-voz] [data-ir-mudar]').exists()).toBe(false);
    expect(semMudar.get('[data-voz]').text()).toContain(
      `${GAVETA}.VOZ_TEXTO_SEM_ACAO`
    );
  });
});

// #3606 C1 — "Depois da ligação, mandar no WhatsApp o que ficou combinado" (`escreve_depois`): opção do dono,
// desligada por padrão, só à vista quando o agente atende alguma ligação.
describe('GavetaLigacoes e o combinado por escrito (#3606)', () => {
  beforeEach(() => gravar.mockClear());

  const caixa = wrapper =>
    wrapper.get('[data-escreve-depois] [role="checkbox"]');
  const salvar = async wrapper => {
    await wrapper.get('[data-salvar]').trigger('click');
    await flushPromises();
  };

  it('da primeira vez vem desmarcada e grava escreve_depois: false', async () => {
    const wrapper = montar(null);
    expect(caixa(wrapper).attributes('aria-checked')).toBe('false');
    await salvar(wrapper);
    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({ escreve_depois: false })
    );
  });

  it('marcar grava escreve_depois: true', async () => {
    const wrapper = montar(null);
    await caixa(wrapper).trigger('click');
    expect(caixa(wrapper).attributes('aria-checked')).toBe('true');
    await salvar(wrapper);
    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({ escreve_depois: true })
    );
  });

  it('a regra gravada com a opção abre marcada, e desmarcar grava false', async () => {
    const wrapper = montar({
      inbound: true,
      answer: { business_hours: 'now', outside: 'now', rings: 4 },
      escreve_depois: true,
    });
    expect(caixa(wrapper).attributes('aria-checked')).toBe('true');
    await caixa(wrapper).trigger('click');
    await salvar(wrapper);
    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({ escreve_depois: false })
    );
  });

  it('a caixa é descrita pela dica (o que vale mesmo sem marcar)', () => {
    const wrapper = montar(null);
    const dica = caixa(wrapper).attributes('aria-describedby');
    expect(
      wrapper.get(`[data-escreve-depois] [id="${dica}"]`).text()
    ).toContain('DEPOIS_DICA');
  });

  it('com "Não atende" no horário e fora dele, a seção some', () => {
    const wrapper = montar({
      inbound: false,
      answer: { business_hours: 'never', outside: 'never', rings: 4 },
    });
    expect(wrapper.find('[data-escreve-depois]').exists()).toBe(false);
  });
});

// #3662 — o sotaque da voz: só com a lista `sotaques` (GPT-Live), três modos, e a voz masculina fica no padrão.
describe('GavetaLigacoes e o sotaque (#3662)', () => {
  const SOTAQUES = ['belo_horizonte', 'porto_alegre', 'recife'];
  const montarSotaque = (regra, extra = {}) =>
    mount(GavetaLigacoes, {
      props: {
        agente: { id: 7 },
        nome: 'Bia',
        ligacoes: {
          ...LIGACOES,
          voz: 'feminina',
          sotaques: SOTAQUES,
          regra,
          ...extra,
        },
      },
      global: {
        stubs: {
          AgenteGaveta: {
            template: '<div><slot /><slot name="rodape" /></div>',
          },
        },
      },
    });
  const modos = wrapper =>
    wrapper
      .get('[data-sotaque] [role="radiogroup"]')
      .findAll('[role="radio"]:not([data-sotaque-opcao])');
  const salvar = async wrapper => {
    await wrapper.get('[data-salvar]').trigger('click');
    await flushPromises();
  };
  const REGRA = {
    inbound: true,
    answer: { business_hours: 'now', outside: 'now', rings: 4 },
  };

  beforeEach(() => gravar.mockClear());

  it('sem a lista (sem o GPT-Live) não mostra o sotaque e devolve o gravado como estava', async () => {
    const wrapper = montarSotaque(
      { ...REGRA, sotaque: { modo: 'ddd', escolhido: 'recife' } },
      { sotaques: null }
    );
    expect(wrapper.find('[data-sotaque]').exists()).toBe(false);
    await salvar(wrapper);
    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({
        sotaque: { modo: 'ddd', escolhido: 'recife' },
      })
    );
  });

  it('abre no padrão, com as duas opções Beta', () => {
    const wrapper = montarSotaque(null);
    expect(modos(wrapper)).toHaveLength(3);
    expect(modos(wrapper)[0].attributes('aria-checked')).toBe('true');
    expect(wrapper.findAll('[data-sotaque] [data-etiqueta]')).toHaveLength(2);
    expect(wrapper.find('[data-lista-sotaques]').exists()).toBe(false);
  });

  it('escolher sem sotaque marcado pede um, sem salvar; marcado, grava o modo e o sotaque', async () => {
    const wrapper = montarSotaque(REGRA);
    await modos(wrapper)[1].trigger('click');
    expect(wrapper.findAll('[data-sotaque-opcao]')).toHaveLength(3);

    await salvar(wrapper);
    expect(gravar).not.toHaveBeenCalled();
    expect(wrapper.find('[data-falta-sotaque]').exists()).toBe(true);

    await wrapper.get('[data-sotaque-opcao="porto_alegre"]').trigger('click');
    expect(wrapper.find('[data-falta-sotaque]').exists()).toBe(false);
    await salvar(wrapper);
    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({
        sotaque: { modo: 'escolher', escolhido: 'porto_alegre' },
      })
    );
  });

  it('as setas andam e marcam na lista de sotaques', async () => {
    const wrapper = montarSotaque({
      ...REGRA,
      sotaque: { modo: 'escolher', escolhido: 'recife' },
    });
    await wrapper
      .get('[data-sotaque-opcao="recife"]')
      .trigger('keydown', { key: 'ArrowDown' });
    expect(
      wrapper
        .get('[data-sotaque-opcao="belo_horizonte"]')
        .attributes('aria-checked')
    ).toBe('true');
  });

  it('pelo DDD guarda o sotaque da última escolha', async () => {
    const wrapper = montarSotaque({
      ...REGRA,
      sotaque: { modo: 'escolher', escolhido: 'recife' },
    });
    await modos(wrapper)[2].trigger('click');
    expect(wrapper.find('[data-aviso-beta]').exists()).toBe(true);
    await salvar(wrapper);
    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({ sotaque: { modo: 'ddd', escolhido: 'recife' } })
    );
  });

  it('na voz masculina, as opções Beta ficam desligadas, o padrão marcado e a escolha guardada', async () => {
    const wrapper = montarSotaque(
      { ...REGRA, sotaque: { modo: 'escolher', escolhido: 'recife' } },
      { voz: 'masculina' }
    );
    expect(modos(wrapper)[0].attributes('aria-checked')).toBe('true');
    expect(modos(wrapper)[1].attributes('aria-disabled')).toBe('true');
    expect(modos(wrapper)[2].attributes('aria-disabled')).toBe('true');
    // As amostras são todas da voz feminina: na masculina, nenhuma.
    expect(wrapper.find('[data-ouvir]').exists()).toBe(false);
    await salvar(wrapper);
    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({
        sotaque: { modo: 'escolher', escolhido: 'recife' },
      })
    );
  });

  it('na voz masculina, com o sotaque gravado fora da lista, salva no padrão em vez de travar', async () => {
    const wrapper = montarSotaque(
      { ...REGRA, sotaque: { modo: 'escolher', escolhido: 'manaus' } },
      { voz: 'masculina' }
    );
    await salvar(wrapper);
    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({ sotaque: { modo: 'padrao' } })
    );
  });

  it('pelo DDD mostra o sotaque de cada região, em palavras, com o padrão no fim', async () => {
    const wrapper = montarSotaque({ ...REGRA, sotaque: { modo: 'ddd' } });
    expect(wrapper.find('[data-regioes] li').exists()).toBe(false);
    await wrapper.get('[data-ver-regioes]').trigger('click');
    expect(wrapper.findAll('[data-regioes] li')).toHaveLength(4);
    expect(wrapper.find('[data-ouvir-regiao="sao_paulo"]').exists()).toBe(true);
  });

  it('recolher as regiões para a amostra que está tocando', async () => {
    const pause = vi.fn();
    vi.stubGlobal(
      'Audio',
      vi.fn(() => ({ play: vi.fn(() => Promise.resolve()), pause }))
    );
    const wrapper = montarSotaque({ ...REGRA, sotaque: { modo: 'ddd' } });
    await wrapper.get('[data-ver-regioes]').trigger('click');
    await wrapper.get('[data-ouvir-regiao="recife"]').trigger('click');
    await flushPromises();
    await wrapper.get('[data-ver-regioes]').trigger('click');
    expect(pause).toHaveBeenCalled();
    vi.unstubAllGlobals();
  });

  it('a amostra que não toca diz, na linha dela, que a escolha vale do mesmo jeito', async () => {
    const play = vi.fn(() => Promise.reject(new Error('sem som')));
    vi.stubGlobal(
      'Audio',
      vi.fn(() => ({ play, pause: vi.fn() }))
    );
    const wrapper = montarSotaque(REGRA);
    await wrapper.get('[data-ouvir="sao_paulo"]').trigger('click');
    await flushPromises();
    expect(play).toHaveBeenCalled();
    expect(wrapper.find('[data-sem-som]').exists()).toBe(true);
    // Trocar de modo some com a frase junto com o botão.
    await modos(wrapper)[1].trigger('click');
    expect(wrapper.find('[data-sem-som]').exists()).toBe(false);
    vi.unstubAllGlobals();
  });

  // #3759: o contratado só atende com a instrução de voz dele, que cota na ligação: a gaveta não diz que ele não cota.
  // "Depois da ligação" só chama o cliente quando a ligação cai. A Lia não tem a gaveta (o servidor não manda).
  describe('contratado (#3642)', () => {
    const G = 'AGENTS.JORNADA.PAGINA.LIGACOES.GAVETA';
    const abrir = (agente, extra = {}) =>
      mount(GavetaLigacoes, {
        props: {
          agente,
          nome: 'Bia',
          ligacoes: { ...LIGACOES, regra: { inbound: true }, ...extra },
        },
        global: {
          stubs: {
            AgenteGaveta: { template: '<div><slot /></div>' },
            AgenteBotao: { template: '<button><slot /></button>' },
          },
        },
      });

    it('o agente comum: o "depois" de sempre', () => {
      const wrapper = abrir({ id: 7 });
      expect(wrapper.text()).toContain(`${G}.ESCREVE_DEPOIS_TEXTO`);
      expect(wrapper.text()).not.toContain('_CONTRATADO');
    });

    const contratado = {
      id: 7,
      contratado: {
        modelo: 'seguro_viagem_universal',
        nome_corretora: 'Corretora Exemplo',
      },
    };

    it('pronto: nada de "não cota", e o "depois" próprio', () => {
      const wrapper = abrir(contratado, { pronta: true });
      expect(wrapper.text()).not.toContain(`${G}.COTACAO_TITULO`);
      expect(wrapper.text()).not.toContain(`${G}.COTACAO_TEXTO`);
      expect(wrapper.find('[data-preparando]').exists()).toBe(false);
      expect(wrapper.text()).toContain(`${G}.DEPOIS_DICA`);
      expect(wrapper.text()).toContain(`${G}.ESCREVE_DEPOIS_TEXTO_CONTRATADO`);
      expect(wrapper.text()).toContain(`${G}.ATENDER_TEXTO_CONTRATADO`);
    });

    // Sem o nome da corretora a instrução de voz não se monta e ele não atende: o quadro não diz "não precisa fazer nada".
    it('sem o nome da corretora: o quadro diz que falta o nome', () => {
      const wrapper = abrir(
        { id: 7, contratado: { modelo: 'seguro_viagem_universal' } },
        { pronta: false, falta: 'corretora' }
      );
      expect(wrapper.get('[data-preparando]').text()).toContain(
        `${G}.PREPARANDO_TEXTO_SEM_CORRETORA`
      );
      expect(wrapper.find('[data-sem-corretora-rodape]').exists()).toBe(true);
    });

    it('em preparo: o quadro do topo, sem mandar ligar para ouvir nem dizer que já atende', () => {
      const wrapper = abrir(contratado, { pronta: false });
      expect(wrapper.get('[data-preparando]').text()).toContain(
        `${G}.PREPARANDO_TEXTO`
      );
      expect(wrapper.text()).toContain(`${G}.ATENDER_TEXTO_PREPARANDO`);
      expect(wrapper.text()).toContain(
        `${G}.VOZ_A_ESCOLHER_TEXTO_SEM_ACAO_PREPARANDO`
      );
    });

    it('em preparo e sem a chave: um quadro só, o da chave, com o texto dos dois', () => {
      const wrapper = abrir(contratado, {
        pronta: false,
        chave_propria: false,
      });
      expect(wrapper.find('[data-preparando]').exists()).toBe(false);
      expect(wrapper.get('[data-aviso-chave]').text()).toContain('_PREPARANDO');
    });
  });

  // #3759: na caixa da API oficial, a agente atende no máximo aos 15 s (3 toques), ou a Meta derruba a ligação.
  it('na caixa da API oficial, não deixa passar de 3 toques', async () => {
    const wrapper = montar(
      {
        inbound: true,
        answer: { business_hours: 'after_rings', outside: 'now', rings: 6 },
      },
      { teto_de_toques: 3 }
    );

    expect(wrapper.find('[data-toques] output').text()).toBe('3');
    expect(wrapper.find('[data-mais]').attributes('disabled')).toBeDefined();
    expect(wrapper.find('[data-teto-de-toques]').exists()).toBe(true);

    // Sem mexer no contador, grava os 6 toques de antes: valem nas caixas do celular.
    await wrapper.get('[data-salvar]').trigger('click');
    await flushPromises();
    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({
        answer: expect.objectContaining({ rings: 6 }),
      })
    );
  });

  // /code-review, 12/12: quem desce e sobe de novo até 3 escolheu 3, mesmo igual ao que a tela já mostrava.
  it('na caixa da API oficial, mexer no contador grava o que a pessoa escolheu', async () => {
    const wrapper = montar(
      {
        inbound: true,
        answer: { business_hours: 'after_rings', outside: 'now', rings: 6 },
      },
      { teto_de_toques: 3 }
    );

    await wrapper.get('[data-menos]').trigger('click');
    await wrapper.get('[data-mais]').trigger('click');
    await wrapper.get('[data-salvar]').trigger('click');
    await flushPromises();
    expect(gravar).toHaveBeenCalledWith(
      { id: 7 },
      expect.objectContaining({
        answer: expect.objectContaining({ rings: 3 }),
      })
    );
  });
});

// #3845 — o resumo vem primeiro e as escolhas ficam recolhidas atrás do "Ajustar"; os caminhos tristes do Salvar.
describe('GavetaLigacoes: resumo e caminhos tristes (#3845)', () => {
  const G = 'AGENTS.JORNADA.PAGINA.LIGACOES.GAVETA';
  const REGRA = {
    inbound: true,
    answer: { business_hours: 'now', outside: 'never', rings: 4 },
  };
  const abrir = ({ agente = { id: 7 }, ...ligacoes } = {}) =>
    mount(GavetaLigacoes, {
      props: {
        agente,
        nome: 'Bia',
        ligacoes: { ...LIGACOES, regra: REGRA, ...ligacoes },
      },
      global: {
        stubs: {
          AgenteGaveta: {
            template: '<div><slot /><slot name="rodape" /></div>',
          },
          AgenteBotao: {
            emits: ['click'],
            template:
              '<button v-bind="$attrs" @click="$emit(\'click\')"><slot /></button>',
          },
          AgenteErro: {
            props: ['titulo'],
            emits: ['acao'],
            template:
              '<div><p data-erro-titulo>{{ titulo }}</p><button data-tentar @click="$emit(\'acao\')" /></div>',
          },
        },
      },
    });
  // v-show: recolhido é display: none.
  const recolhido = wrapper =>
    (wrapper.get('[data-ajustes]').attributes('style') || '').includes(
      'display: none'
    );
  const salvar = async wrapper => {
    await wrapper.get('[data-salvar]').trigger('click');
    await flushPromises();
  };

  beforeEach(() => {
    gravar.mockReset();
    gravar.mockImplementation(async () => ({}));
    permissoes.chave = true;
  });

  it('o resumo diz o que acontece; as escolhas abrem no Ajustar e o resumo acompanha', async () => {
    const wrapper = abrir();
    const ajustes = wrapper.get('[data-ajustes]');
    expect(recolhido(wrapper)).toBe(true);
    expect(wrapper.get('[data-resumo-quando]').text()).toContain(
      'AGENTS.JORNADA.PAGINA.LIGACOES.REGRA.NOW'
    );
    const ajustar = wrapper.get('[data-ajustar]');
    expect(ajustar.attributes('aria-expanded')).toBe('false');
    expect(ajustar.attributes('aria-controls')).toBe(ajustes.attributes('id'));

    await ajustar.trigger('click');
    expect(recolhido(wrapper)).toBe(false);
    expect(wrapper.get('[data-ajustar]').attributes('aria-expanded')).toBe(
      'true'
    );
    expect(wrapper.get('[data-ajustar]').text()).toBe(`${G}.RECOLHER`);

    await wrapper.findAll('[role="radio"]')[0].trigger('click');
    expect(wrapper.get('[data-resumo-quando] dd').text()).toBe(
      `${G}.RESUMO.NAO_ATENDE`
    );
    expect(wrapper.find('[data-resumo-depois]').exists()).toBe(false);
  });

  it('em preparo, as escolhas também começam recolhidas atrás do resumo', () => {
    const wrapper = abrir({ pronta: false, falta: 'preparo' });
    expect(wrapper.find('[data-preparando]').exists()).toBe(true);
    expect(recolhido(wrapper)).toBe(true);
    expect(wrapper.get('[data-resumo]').text()).toContain(
      `${G}.ATENDER_TEXTO_PREPARANDO`
    );
  });

  it('salvar falhando: o aviso do rodapé, nada fecha e "Tentar de novo" grava de novo', async () => {
    gravar.mockRejectedValueOnce(new Error('rede'));
    const wrapper = abrir();
    await salvar(wrapper);
    expect(wrapper.get('[data-erro-titulo]').text()).toBe(`${G}.ERRO`);
    expect(wrapper.find('[data-salvar]').exists()).toBe(false);
    expect(wrapper.emitted('fechar')).toBeUndefined();
    expect(useAlert).not.toHaveBeenCalled();

    await wrapper.get('[data-tentar]').trigger('click');
    await flushPromises();
    expect(gravar).toHaveBeenCalledTimes(2);
    expect(wrapper.emitted('fechar')).toHaveLength(1);
  });

  it('sem permissão de colocar a chave: o quadro manda pedir, e o Salvar só salva', async () => {
    permissoes.chave = false;
    const wrapper = abrir({ chave_propria: false });
    expect(wrapper.get('[data-aviso-chave]').text()).toContain(
      `${G}.SEM_CHAVE_EQUIPE`
    );
    expect(wrapper.get('[data-salvar]').text()).toBe(`${G}.SALVAR`);
    await salvar(wrapper);
    expect(wrapper.emitted('fechar')).toHaveLength(1);
  });

  it('sem permissão de colocar a chave e sem a corretora: o Salvar ainda leva ao nome', async () => {
    permissoes.chave = false;
    const wrapper = abrir({
      agente: { id: 9, contratado: { nome_corretora: '' } },
      chave_propria: false,
      pronta: false,
      falta: 'corretora',
    });
    expect(wrapper.get('[data-aviso-chave]').text()).toContain(
      `${G}.SEM_CHAVE_EQUIPE_SEM_CORRETORA`
    );
    expect(wrapper.get('[data-salvar]').text()).toBe(`${G}.SALVAR_E_CORRETORA`);
    await salvar(wrapper);
    // Antes de abrir a outra gaveta, a pessoa sabe que ficou guardado.
    expect(useAlert).toHaveBeenCalledWith(`${G}.SALVO_E_CORRETORA`);
    expect(wrapper.emitted('corretora')).toHaveLength(1);
  });

  it('"Não atende" em tudo: o aviso de salvo não fala em jeito novo de atender', async () => {
    const wrapper = abrir({
      regra: {
        inbound: false,
        answer: { business_hours: 'never', outside: 'never', rings: 4 },
      },
    });
    await salvar(wrapper);
    expect(useAlert).toHaveBeenCalledWith(`${G}.SALVO_NAO_ATENDE`);
    expect(wrapper.emitted('fechar')).toHaveLength(1);
  });

  it('sotaque sem escolha com as escolhas recolhidas: abre os ajustes e pede qual', async () => {
    const wrapper = abrir({
      voz: 'feminina',
      sotaques: ['recife'],
      regra: { ...REGRA, sotaque: { modo: 'escolher', escolhido: 'fora' } },
    });
    expect(recolhido(wrapper)).toBe(true);
    await salvar(wrapper);
    expect(gravar).not.toHaveBeenCalled();
    expect(recolhido(wrapper)).toBe(false);
  });
});
