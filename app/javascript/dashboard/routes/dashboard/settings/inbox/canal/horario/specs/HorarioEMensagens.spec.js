// #3669 — a parte "Horário e mensagens": chave salva na hora com "Salvo · Desfazer", texto salva no botão, erro no
// próprio cartão com "Tentar de novo", modo só ver e a pesquisa de satisfação (com o modelo da Meta no WhatsApp).
import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import HorarioEMensagens from '../HorarioEMensagens.vue';

withFullI18n('pt_BR');
Element.prototype.scrollIntoView = () => {};

// #3850: o fuso aparece no cartão fechado só quando é outro que o deste aparelho.
const resolvedOptionsDeVerdade = Intl.DateTimeFormat.prototype.resolvedOptions;
const aparelhoEm = fuso => {
  const original = resolvedOptionsDeVerdade;
  vi.spyOn(Intl.DateTimeFormat.prototype, 'resolvedOptions').mockImplementation(
    function opcoes() {
      return { ...original.call(this), timeZone: fuso };
    }
  );
};

const quemAtende = vi.hoisted(() => ({ daCaixa: vi.fn() }));
vi.mock('dashboard/api/autonomia/quemAtende', () => ({ default: quemAtende }));

const linha = (dia, abre, fecha) => ({
  day_of_week: dia,
  closed_all_day: false,
  open_all_day: false,
  open_hour: Math.floor(abre / 60),
  open_minutes: abre % 60,
  close_hour: Math.floor(fecha / 60),
  close_minutes: fecha % 60,
});

const CAIXA = {
  id: 7,
  name: 'WhatsApp Loja Centro',
  channel_type: 'Channel::Api',
  working_hours_enabled: true,
  timezone: 'America/Sao_Paulo',
  out_of_office_message: 'Voltamos às 9h.',
  greeting_enabled: false,
  greeting_message: '',
  csat_survey_enabled: false,
  csat_config: {},
  working_hours: [
    { day_of_week: 0, closed_all_day: true },
    ...[1, 2, 3, 4, 5].map(d => linha(d, 540, 1080)),
    { day_of_week: 6, closed_all_day: true },
  ],
};

const montar = ({
  inbox = CAIXA,
  papel = 'administrator',
  porCaixa = false,
  atualizar = () => Promise.resolve(),
  modelo = { template_exists: false },
  criar = null,
  horarioUnico = true,
} = {}) => {
  const dispatch = vi.fn((acao, dados) => {
    if (acao === 'inboxes/updateInbox') return atualizar(dados);
    if (acao === 'inboxes/getCSATTemplateStatus')
      return Promise.resolve(modelo);
    if (acao === 'inboxes/createCSATTemplate') {
      if (criar) return criar(dados);
      return Promise.resolve({
        template: {
          name: 'pesquisa_7',
          template_id: 'm1',
          language: 'pt_BR',
          status: 'PENDING',
        },
      });
    }
    return Promise.resolve();
  });
  const store = createStore({
    getters: {
      getCurrentAccountId: () => 1,
      getCurrentRole: () => papel,
      getCurrentUser: () => ({
        id: 1,
        accounts: [{ id: 1, role: papel, permissions: [papel] }],
      }),
      getCurrentCustomRoleId: () => null,
      'accounts/isFeatureEnabledonAccount': () => () => horarioUnico,
      'accounts/getAccount': () => () => ({
        id: 1,
        autonomia_agente_ia_por_caixa: porCaixa,
      }),
      'labels/getLabels': () => [{ title: 'vip' }, { title: 'suporte' }],
    },
  });
  store.dispatch = dispatch;
  const wrapper = mount(HorarioEMensagens, {
    props: { inbox },
    attachTo: document.body,
    global: {
      plugins: [store],
      stubs: {
        WeeklyAvailability: {
          template: '<div data-semana-de-sempre><input data-campo /></div>',
        },
        'router-link': {
          props: ['to'],
          template: '<a :data-to="to.name"><slot /></a>',
        },
      },
    },
  });
  return { wrapper, dispatch };
};

// Liga a pesquisa. No WhatsApp oficial sem modelo, a chave abre a pergunta primeiro: salvar é o que manda e liga.
const ligarPesquisa = async wrapper => {
  await wrapper
    .find('[data-pesquisa-de-satisfacao] [data-chave]')
    .trigger('click');
  await flushPromises();
  const edicao = wrapper.find('[data-pesquisa-de-satisfacao] [data-edicao]');
  if (edicao.exists()) {
    await edicao.trigger('submit');
    await flushPromises();
  }
};

const salvos = dispatch =>
  dispatch.mock.calls
    .filter(([acao]) => acao === 'inboxes/updateInbox')
    .map(([, dados]) => dados);

describe('HorarioEMensagens', () => {
  afterEach(() => {
    document.body.innerHTML = '';
    quemAtende.daCaixa.mockReset();
    vi.restoreAllMocks();
  });

  it('liga as boas-vindas na hora, com o texto padrão em português, e desfaz', async () => {
    const { wrapper, dispatch } = montar();
    await wrapper.find('[data-boas-vindas] [data-chave]').trigger('click');
    await flushPromises();

    expect(salvos(dispatch)[0]).toEqual({
      id: 7,
      formData: false,
      greeting_enabled: true,
      greeting_message: 'Oi! Que bom falar com você. Em que podemos ajudar?',
    });
    expect(wrapper.find('[data-salvo]').text()).toContain(
      'as boas-vindas estão ligadas'
    );

    await wrapper.find('[data-desfazer]').trigger('click');
    await flushPromises();
    expect(salvos(dispatch)[1]).toEqual({
      id: 7,
      formData: false,
      greeting_enabled: false,
    });
    expect(wrapper.find('[data-salvo]').text()).toContain('voltou como estava');
  });

  it('não deu para salvar: mostra o aviso no cartão e tenta de novo com o mesmo pedido', async () => {
    let vez = 0;
    const atualizar = () => {
      vez += 1;
      return vez === 1 ? Promise.reject(new Error('rede')) : Promise.resolve();
    };
    const { wrapper, dispatch } = montar({ atualizar });
    await wrapper.find('[data-boas-vindas] [data-chave]').trigger('click');
    await flushPromises();

    const erro = wrapper.find('[data-boas-vindas] [data-erro-ao-salvar]');
    expect(erro.text()).toContain('Não deu para salvar');
    expect(erro.text()).toContain('Nada mudou');
    expect(erro.find('[data-pedir-ajuda]').exists()).toBe(true);

    await erro.find('[data-tentar]').trigger('click');
    await flushPromises();
    expect(salvos(dispatch)).toHaveLength(2);
    expect(salvos(dispatch)[1]).toEqual(salvos(dispatch)[0]);
    expect(wrapper.find('[data-erro-ao-salvar]').exists()).toBe(false);
  });

  it('o texto da mensagem salva no botão, com o balão mudando junto', async () => {
    const { wrapper, dispatch } = montar();
    const fora = wrapper.find('[data-fora-do-horario]');
    await fora.find('[data-editar]').trigger('click');
    await fora.find('textarea').setValue('Já voltamos!');
    expect(fora.find('[data-texto-do-balao]').text()).toBe('Já voltamos!');

    await fora.find('[data-edicao]').trigger('submit');
    await flushPromises();
    expect(salvos(dispatch)[0]).toEqual({
      id: 7,
      formData: false,
      out_of_office_message: 'Já voltamos!',
    });
    expect(fora.find('[data-edicao]').exists()).toBe(false);
  });

  it('aberto 24 horas, a mensagem de fora do horário diz por quê e leva ao horário; os dias ligam com "Usar este horário"', async () => {
    Element.prototype.scrollIntoView = vi.fn();
    const { wrapper, dispatch } = montar({
      inbox: { ...CAIXA, working_hours_enabled: false },
    });
    expect(wrapper.find('[data-resumo-do-horario]').text()).toBe(
      'A qualquer hora, todos os dias'
    );
    expect(wrapper.find('[data-atalho="24h"]').attributes('aria-pressed')).toBe(
      'true'
    );
    const fora = wrapper.find('[data-fora-do-horario]');
    // Travada por regra: sem a chave (que não faria nada) e uma frase só com o porquê e o caminho (#3850).
    expect(fora.find('[data-chave]').exists()).toBe(false);
    expect(fora.find('[data-chave-travada]').exists()).toBe(false);
    expect(fora.find('[data-precisa-do-horario]').text()).toContain(
      'Seu canal atende a qualquer hora, então esta mensagem não é usada.'
    );

    await fora.find('[data-ligar-horario]').trigger('click');
    await flushPromises();
    expect(salvos(dispatch)).toHaveLength(0);
    const cartao = wrapper.find('[data-cartao-do-horario]');
    expect(document.activeElement).toBe(cartao.find('h3').element);
    expect(cartao.classes()).toContain('ring-n-blue-8');
    // #3850: o caminho abre o editor, com os atalhos à vista.
    expect(cartao.find('[data-editor-do-horario]').isVisible()).toBe(true);
    expect(cartao.find('[data-atalhos]').isVisible()).toBe(true);

    // "Ajustar por dia" abre os dias; com 24 horas escolhido, o botão liga o horário com eles.
    expect(cartao.find('[data-bloco-dos-dias]').isVisible()).toBe(false);
    await cartao.find('[data-ajustar-por-dia]').trigger('click');
    await flushPromises();
    expect(cartao.find('[data-bloco-dos-dias]').isVisible()).toBe(true);
    expect(cartao.find('[data-se-ligar]').exists()).toBe(true);
    expect(cartao.findAll('[data-dia]')).toHaveLength(7);
    const botao = cartao.find('[data-salvar-dias]');
    expect(botao.attributes('label')).toBe('Usar este horário');
    await botao.trigger('click');
    await flushPromises();
    expect(salvos(dispatch)[0]).toMatchObject({
      working_hours_enabled: true,
    });
    expect(salvos(dispatch)[0].working_hours).toHaveLength(7);
  });

  it('quem só pode ver enxerga tudo, com as chaves travadas', () => {
    const { wrapper } = montar({ papel: 'agent' });
    expect(wrapper.find('[data-pesquisa-de-satisfacao]').exists()).toBe(true);
    wrapper.findAll('[data-chave]').forEach(chave => {
      expect(chave.attributes('disabled')).toBeDefined();
    });
    expect(wrapper.find('[data-editar]').exists()).toBe(false);
    expect(wrapper.find('[data-salvar-dias]').exists()).toBe(false);
  });

  it('sem a flag do horário único, quem só vê lê o horário e a mensagem de fora do horário, sem formulário (#3790)', () => {
    aparelhoEm('Europe/Lisbon');
    const { wrapper } = montar({ papel: 'agent', horarioUnico: false });
    // O formulário de sempre (editor rico, seletores que vão para o body) não aparece: nada para escrever nem abrir.
    expect(wrapper.find('[data-semana-de-sempre]').exists()).toBe(false);
    expect(wrapper.find('[contenteditable]').exists()).toBe(false);
    // Só as caixas dos dias, recolhidas em "Ajustar por dia" e travadas: nenhum campo de escrever.
    expect(
      wrapper.findAll('textarea, select, input:not([type="checkbox"])').length
    ).toBe(0);
    wrapper.findAll('input').forEach(caixa => {
      expect(caixa.attributes('disabled')).toBeDefined();
    });
    expect(wrapper.find('[data-resumo-do-horario]').text()).toContain(
      '9h às 18h'
    );
    expect(wrapper.find('[data-fora-do-horario]').text()).toContain(
      'Voltamos às 9h.'
    );
    // Os atalhos são escolhas: quem só vê fica com a resposta (o resumo).
    expect(wrapper.find('[data-atalhos]').exists()).toBe(false);
    // Sem o horário único, o fuso é o do canal, e mudá-lo não é na conta.
    expect(wrapper.find('[data-fuso]').text()).toBe(
      'Fuso do canal: America/Sao Paulo'
    );
    expect(wrapper.find('[data-mensagens-automaticas]').text()).not.toContain(
      'salva na hora'
    );
    wrapper.findAll('[data-chave]').forEach(chave => {
      expect(chave.attributes('disabled')).toBeDefined();
    });
    expect(wrapper.find('[data-editar]').exists()).toBe(false);
    expect(wrapper.find('[data-salvar-dias]').exists()).toBe(false);

    // Quem muda continua no horário de sempre.
    const dono = montar({ horarioUnico: false }).wrapper;
    expect(dono.find('[data-semana-de-sempre]').exists()).toBe(true);
    expect(dono.find('[data-resumo-do-horario]').exists()).toBe(false);
    expect(dono.find('[data-fora-do-horario]').exists()).toBe(false);
  });

  it('o balão mostra o nome do contato como o cliente lê, nunca a variável', () => {
    const { wrapper } = montar({
      inbox: {
        ...CAIXA,
        out_of_office_message: 'Oi, {{contact.name}}! Voltamos às 9h.',
      },
    });
    const fora = wrapper.find('[data-fora-do-horario] [data-texto-do-balao]');
    expect(fora.text()).toBe('Oi, Maria! Voltamos às 9h.');
  });

  it('a frase do agente de IA sai do "Quando atende" dele', async () => {
    quemAtende.daCaixa.mockResolvedValue({
      data: {
        primeiro: { tipo: 'plataforma', id: 3, name: 'Bia' },
        quando_primeiro: 'business_hours',
      },
    });
    const { wrapper } = montar({ porCaixa: true });
    await flushPromises();
    expect(wrapper.find('[data-frase-do-horario]').text()).toBe(
      'Bia responde só dentro deste horário. Este horário vale para as pessoas da equipe e para a mensagem de fora do horário.'
    );
  });

  it('sem agente de IA da plataforma, a frase fala só da equipe', async () => {
    const { wrapper } = montar();
    await flushPromises();
    expect(quemAtende.daCaixa).not.toHaveBeenCalled();
    expect(wrapper.find('[data-frase-do-horario]').text()).toBe(
      'Este horário vale para as pessoas da equipe e para a mensagem de fora do horário.'
    );
  });

  describe('horário da equipe', () => {
    // #3850: a primeira tela tem a resposta e um botão; os atalhos, os dias e o fuso ficam atrás dele.
    it('abre só com a resposta e "Mudar o horário"', async () => {
      aparelhoEm('Europe/Lisbon');
      const { wrapper } = montar();
      const mudar = wrapper.find('[data-mudar-horario]');
      expect(mudar.text()).toBe('Mudar o horário');
      expect(mudar.attributes('aria-expanded')).toBe('false');
      expect(wrapper.find('[data-editor-do-horario]').isVisible()).toBe(false);
      expect(wrapper.find('[data-mudar-fuso]').exists()).toBe(false);

      await mudar.trigger('click');
      expect(mudar.attributes('aria-expanded')).toBe('true');
      expect(mudar.text()).toBe('Pronto');
      expect(wrapper.find('[data-editor-do-horario]').isVisible()).toBe(true);
      expect(wrapper.find('[data-mudar-fuso]').exists()).toBe(true);
      // Horário comercial gravado: os dias ficam recolhidos.
      expect(wrapper.find('[data-bloco-dos-dias]').isVisible()).toBe(false);
    });

    it('escolher um atalho grava, fecha o editor e devolve o foco ao botão', async () => {
      const { wrapper, dispatch } = montar();
      await wrapper.find('[data-mudar-horario]').trigger('click');
      await wrapper.find('[data-atalho="todos"]').trigger('click');
      await flushPromises();
      expect(salvos(dispatch)).toHaveLength(1);
      expect(wrapper.find('[data-editor-do-horario]').isVisible()).toBe(false);
      expect(document.activeElement).toBe(
        wrapper.find('[data-mudar-horario]').element
      );
      expect(
        wrapper.find('[data-cartao-do-horario] [data-salvo]').exists()
      ).toBe(true);
    });

    it('não deu para gravar o atalho: o editor fica aberto, com o erro', async () => {
      const { wrapper, dispatch } = montar();
      dispatch.mockRejectedValueOnce(new Error('fora do ar'));
      await wrapper.find('[data-mudar-horario]').trigger('click');
      await wrapper.find('[data-atalho="todos"]').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-editor-do-horario]').isVisible()).toBe(true);
      // O erro diz qual atalho não gravou e como o horário ficou.
      expect(
        wrapper.find('[data-cartao-do-horario] [data-erro-ao-salvar]').text()
      ).toContain(
        'Não mudou para Todos os dias. O horário de cima continua valendo.'
      );
      // Desistiu ("Pronto"): o erro sai junto, e o "Tentar de novo" dele não fica para trás.
      await wrapper.find('[data-mudar-horario]').trigger('click');
      expect(wrapper.find('[data-erro-ao-salvar]').exists()).toBe(false);
    });

    it('erro ao salvar os dias e "Descartar mudanças": nenhum "Tentar de novo" grava o que foi descartado', async () => {
      const { wrapper, dispatch } = montar();
      const mudar = wrapper.find('[data-mudar-horario]');
      await mudar.trigger('click');
      await wrapper.find('[data-ajustar-por-dia]').trigger('click');
      await wrapper.find('[data-dia] input[type="checkbox"]').setValue(false);
      dispatch.mockRejectedValueOnce(new Error('fora do ar'));
      await wrapper.find('[data-salvar-dias]').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-erro-ao-salvar]').exists()).toBe(true);
      expect(mudar.text()).toBe('Descartar mudanças');
      await mudar.trigger('click');
      expect(wrapper.find('[data-erro-ao-salvar]').exists()).toBe(false);
      expect(wrapper.find('[data-descartou]').exists()).toBe(true);
    });

    describe('escolher um horário pelo "Fora do horário" volta para a mensagem depois de gravar', () => {
      const escolherPeloFora = async texto => {
        Element.prototype.scrollIntoView = vi.fn();
        let tela = null;
        const caixa = {
          ...CAIXA,
          working_hours_enabled: false,
          out_of_office_message: texto,
        };
        const { wrapper } = montar({
          inbox: caixa,
          atualizar: async dados => {
            await tela.setProps({ inbox: { ...caixa, ...dados } });
          },
        });
        tela = wrapper;
        await wrapper.find('[data-ligar-horario]').trigger('click');
        expect(wrapper.find('[data-dica-do-editor]').text()).toBe(
          'Escolha o horário. Depois voltamos para a mensagem de fora do horário.'
        );
        await wrapper.find('[data-atalho="comercial"]').trigger('click');
        await flushPromises();
        return wrapper;
      };

      it('com o texto guardado, ela já vale: o foco fica na linha, não na chave que a desligaria', async () => {
        const wrapper = await escolherPeloFora('Voltamos às 9h.');
        const deFora = wrapper.find('[data-linha-de-fora]');
        expect(deFora.classes()).toContain('ring-n-blue-8');
        expect(document.activeElement).toBe(deFora.element);
        expect(wrapper.find('[data-volta-de-fora]').text()).toBe(
          'Pronto. A mensagem de fora do horário já está valendo.'
        );
      });

      it('sem texto, o foco vai à chave e a frase diz o toque que falta', async () => {
        const wrapper = await escolherPeloFora('');
        const deFora = wrapper.find('[data-linha-de-fora]');
        expect(document.activeElement).toBe(
          deFora.find('[data-chave]').element
        );
        expect(wrapper.find('[data-volta-de-fora]').text()).toBe(
          'Agora é só tocar na chave para ligar a mensagem.'
        );
      });
    });

    it('gravou no "Tentar de novo": o editor fecha como no caminho de primeira', async () => {
      let falhar = true;
      let tela = null;
      const { wrapper } = montar({
        atualizar: async dados => {
          if (falhar) throw new Error('fora');
          await tela.setProps({ inbox: { ...CAIXA, ...dados } });
        },
      });
      tela = wrapper;
      await wrapper.find('[data-mudar-horario]').trigger('click');
      await wrapper.find('[data-atalho="todos"]').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-editor-do-horario]').isVisible()).toBe(true);
      falhar = false;
      await wrapper
        .find('[data-cartao-do-horario] [data-tentar]')
        .trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-editor-do-horario]').isVisible()).toBe(false);
    });

    it('com o horário personalizado, o editor abre já com os dias', async () => {
      const { wrapper } = montar({
        inbox: {
          ...CAIXA,
          working_hours: [
            { day_of_week: 0, closed_all_day: true },
            linha(1, 480, 1020),
            ...[2, 3, 4, 5].map(d => linha(d, 540, 1080)),
            { day_of_week: 6, closed_all_day: true },
          ],
        },
      });
      await wrapper.find('[data-mudar-horario]').trigger('click');
      expect(wrapper.find('[data-bloco-dos-dias]').isVisible()).toBe(true);
    });

    it('com dias mudados, o botão vira "Descartar mudanças" e nada fica pendente escondido', async () => {
      const { wrapper, dispatch } = montar();
      const mudar = wrapper.find('[data-mudar-horario]');
      await mudar.trigger('click');
      await wrapper.find('[data-ajustar-por-dia]').trigger('click');
      const marcado = () =>
        wrapper.find('[data-dia] input[type="checkbox"]').element.checked;
      const antes = marcado();
      await wrapper.find('[data-dia] input[type="checkbox"]').setValue(!antes);
      expect(mudar.text()).toBe('Descartar mudanças');
      await mudar.trigger('click');
      expect(wrapper.find('[data-editor-do-horario]').isVisible()).toBe(false);
      expect(salvos(dispatch)).toHaveLength(0);
      expect(wrapper.find('[data-descartou]').text()).toContain(
        'Voltou ao horário salvo'
      );
      // "Desfazer" do descarte: o editor reabre com os dias que ela tinha montado.
      await wrapper.find('[data-descartou] [data-desfazer]').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-editor-do-horario]').isVisible()).toBe(true);
      expect(marcado()).toBe(!antes);
      expect(mudar.text()).toBe('Descartar mudanças');
      // Fechar sem descartar ("Pronto" de novo) e reabrir: os dias são os gravados.
      await mudar.trigger('click');
      await mudar.trigger('click');
      expect(mudar.text()).toBe('Pronto');
      expect(marcado()).toBe(antes);
    });

    // /code-review e Codex: fechar depois de gravar não apaga o que ela ainda não salvou.
    it('"24 horas" com dias não salvos grava e deixa o editor aberto com os dias montados', async () => {
      const { wrapper, dispatch } = montar();
      const mudar = wrapper.find('[data-mudar-horario]');
      await mudar.trigger('click');
      await wrapper.find('[data-ajustar-por-dia]').trigger('click');
      const caixa = () => wrapper.find('[data-dia] input[type="checkbox"]');
      const antes = caixa().element.checked;
      await caixa().setValue(!antes);
      await wrapper.find('[data-atalho="24h"]').trigger('click');
      await flushPromises();
      expect(salvos(dispatch)).toHaveLength(1);
      expect(wrapper.find('[data-editor-do-horario]').isVisible()).toBe(true);
      expect(caixa().element.checked).toBe(!antes);
    });

    it('com um pedido no caminho, não dá para fechar nem mexer nos dias', async () => {
      let soltar;
      let tela = null;
      const { wrapper } = montar({
        atualizar: dados =>
          new Promise(resolve => {
            soltar = async () => {
              await tela.setProps({ inbox: { ...CAIXA, ...dados } });
              resolve();
            };
          }),
      });
      tela = wrapper;
      const mudar = wrapper.find('[data-mudar-horario]');
      await mudar.trigger('click');
      await wrapper.find('[data-ajustar-por-dia]').trigger('click');
      await wrapper.find('[data-dia] input[type="checkbox"]').setValue(false);
      await wrapper.find('[data-salvar-dias]').trigger('click');
      await flushPromises();
      expect(mudar.attributes('disabled')).toBeDefined();
      expect(
        wrapper.find('[data-fechar-editor]').attributes('disabled')
      ).toBeDefined();
      expect(
        wrapper.find('[data-dia] input[type="checkbox"]').attributes('disabled')
      ).toBeDefined();
      await soltar();
      await flushPromises();
      expect(wrapper.find('[data-editor-do-horario]').isVisible()).toBe(false);
    });

    it('"Desfazer" com o editor aberto e dias não salvos não fecha nem apaga o que ela montou', async () => {
      let tela = null;
      const { wrapper } = montar({
        atualizar: async dados => {
          await tela.setProps({ inbox: { ...CAIXA, ...dados } });
        },
      });
      tela = wrapper;
      const mudar = wrapper.find('[data-mudar-horario]');
      await mudar.trigger('click');
      await wrapper.find('[data-atalho="todos"]').trigger('click');
      await flushPromises();
      await mudar.trigger('click');
      await wrapper.find('[data-ajustar-por-dia]').trigger('click');
      const caixa = () => wrapper.find('[data-dia] input[type="checkbox"]');
      const antes = caixa().element.checked;
      await caixa().setValue(!antes);
      await wrapper
        .find('[data-cartao-do-horario] [data-desfazer]')
        .trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-editor-do-horario]').isVisible()).toBe(true);
      expect(caixa().element.checked).toBe(!antes);
    });

    it('o fuso só aparece quando a hora do canal é outra que a do aparelho', async () => {
      // Recife e São Paulo dão a mesma hora: o fuso não informa nada, nem no editor.
      aparelhoEm('America/Recife');
      const mesmo = montar().wrapper;
      expect(mesmo.find('[data-fuso]').exists()).toBe(false);
      await mesmo.find('[data-mudar-horario]').trigger('click');
      expect(mesmo.find('[data-fuso]').exists()).toBe(false);
      expect(mesmo.find('[data-mudar-fuso]').exists()).toBe(false);

      aparelhoEm('Europe/Lisbon');
      const { wrapper } = montar();
      expect(wrapper.find('[data-fuso]').text()).toContain(
        'Fuso da conta: America/Sao Paulo'
      );
      expect(wrapper.find('[data-mudar-fuso]').exists()).toBe(false);
      await wrapper.find('[data-mudar-horario]').trigger('click');
      expect(wrapper.find('[data-mudar-fuso]').exists()).toBe(true);
    });

    it('quem só vê não tem "Mudar o horário"', () => {
      const { wrapper } = montar({ papel: 'agent' });
      expect(wrapper.find('[data-mudar-horario]').exists()).toBe(false);
    });

    it('abre com a resposta e o atalho do horário gravado; os dias ficam recolhidos', () => {
      aparelhoEm('Europe/Lisbon');
      const { wrapper } = montar();
      expect(wrapper.find('[data-resumo-do-horario]').text()).toBe(
        'Seg a Sex, 9h às 18h · Sáb e Dom fechados'
      );
      expect(wrapper.find('[data-fuso]').text()).toContain(
        'Fuso da conta: America/Sao Paulo'
      );
      expect(
        wrapper.find('[data-atalho="comercial"]').attributes('aria-pressed')
      ).toBe('true');
      expect(wrapper.find('[data-bloco-dos-dias]').isVisible()).toBe(false);
      expect(
        wrapper.find('[data-ajustar-por-dia]').attributes('aria-expanded')
      ).toBe('false');
    });

    it('o atalho "Todos os dias" salva na hora, com as horas de sempre, e desfaz', async () => {
      const { wrapper, dispatch } = montar();
      await wrapper.find('[data-atalho="todos"]').trigger('click');
      await flushPromises();
      const pedido = salvos(dispatch)[0];
      expect(pedido.working_hours_enabled).toBe(true);
      expect(pedido.working_hours).toHaveLength(7);
      pedido.working_hours.forEach(dia => {
        expect(dia).toMatchObject({ closed_all_day: false, open_hour: 9 });
      });
      expect(
        wrapper.find('[data-cartao-do-horario] [data-salvo]').text()
      ).toContain('atende todos os dias');
      await wrapper.find('[data-desfazer]').trigger('click');
      await flushPromises();
      expect(salvos(dispatch)[1].working_hours[0]).toMatchObject({
        day_of_week: 0,
        closed_all_day: true,
      });
    });

    it('"Tentar de novo" de um atalho que falhou deixa a grade com os dias do atalho', async () => {
      let falhar = true;
      let tela = null;
      // Como o store: gravou, a caixa volta com os campos novos.
      const { wrapper, dispatch } = montar({
        atualizar: async dados => {
          if (falhar) throw new Error('fora');
          await tela.setProps({ inbox: { ...CAIXA, ...dados } });
        },
      });
      tela = wrapper;
      await wrapper.find('[data-atalho="todos"]').trigger('click');
      await flushPromises();
      expect(
        wrapper.find('[data-cartao-do-horario] [data-erro-ao-salvar]').exists()
      ).toBe(true);
      // A grade não mudou: nada foi gravado.
      await wrapper.find('[data-ajustar-por-dia]').trigger('click');
      expect(wrapper.find('[data-falta-salvar]').exists()).toBe(false);
      falhar = false;
      await wrapper
        .find('[data-cartao-do-horario] [data-tentar]')
        .trigger('click');
      await flushPromises();
      expect(salvos(dispatch)).toHaveLength(2);
      // Os dias da grade são os que foram gravados: nada "falta salvar".
      expect(wrapper.find('[data-falta-salvar]').exists()).toBe(false);
      expect(
        wrapper.find('[data-salvar-dias]').attributes('disabled')
      ).toBeDefined();
    });

    it('"24 horas" com os 7 dias o dia todo ainda grava o canal sem horário', async () => {
      const { wrapper, dispatch } = montar({
        inbox: {
          ...CAIXA,
          working_hours: [0, 1, 2, 3, 4, 5, 6].map(d => ({
            day_of_week: d,
            closed_all_day: false,
            open_all_day: true,
          })),
        },
      });
      expect(
        wrapper.find('[data-atalho="24h"]').attributes('aria-pressed')
      ).toBe('true');
      await wrapper.find('[data-atalho="24h"]').trigger('click');
      await flushPromises();
      expect(salvos(dispatch)[0]).toMatchObject({
        working_hours_enabled: false,
      });
    });

    it('"Personalizar" abre os dias sem salvar nada', async () => {
      const { wrapper, dispatch } = montar();
      await wrapper.find('[data-mudar-horario]').trigger('click');
      await wrapper.find('[data-atalho="personalizar"]').trigger('click');
      await flushPromises();
      expect(wrapper.find('[data-bloco-dos-dias]').isVisible()).toBe(true);
      expect(salvos(dispatch)).toHaveLength(0);
    });

    it('o atalho "24 horas" salva na hora e diz que o canal atende a qualquer hora', async () => {
      const { wrapper, dispatch } = montar();
      await wrapper.find('[data-atalho="24h"]').trigger('click');
      await flushPromises();
      expect(salvos(dispatch)[0]).toEqual({
        id: 7,
        formData: false,
        working_hours_enabled: false,
      });
      expect(
        wrapper.find('[data-cartao-do-horario] [data-salvo]').text()
      ).toContain('o canal atende a qualquer hora');
    });

    it('os dias salvam no botão, que só acende quando algo mudou, e copiam o horário do primeiro dia', async () => {
      const { wrapper, dispatch } = montar({
        inbox: {
          ...CAIXA,
          working_hours: [
            { day_of_week: 0, closed_all_day: true },
            linha(1, 480, 1020),
            ...[2, 3, 4, 5].map(d => linha(d, 540, 1080)),
            { day_of_week: 6, closed_all_day: true },
          ],
        },
      });
      // Seg diferente dos outros dias: é "Personalizar".
      const personalizar = wrapper.find('[data-atalho="personalizar"]');
      expect(personalizar.text()).toContain('horário de agora');
      expect(personalizar.attributes('aria-expanded')).toBe('false');
      expect(wrapper.find('[data-resumo-do-horario]').text()).toBe(
        'Segunda, 8h às 17h · Ter a Sex, 9h às 18h · Sáb e Dom fechados'
      );
      await wrapper.find('[data-ajustar-por-dia]').trigger('click');
      const salvar = wrapper.find('[data-salvar-dias]');
      expect(salvar.attributes('disabled')).toBeDefined();
      expect(wrapper.find('[data-copiar]').text()).toBe(
        'Usar o horário de segunda nos outros dias abertos'
      );

      await wrapper.find('[data-copiar]').trigger('click');
      expect(wrapper.find('[data-copiar]').exists()).toBe(false);
      expect(wrapper.find('[data-falta-salvar]').exists()).toBe(true);
      await wrapper.find('[data-salvar-dias]').trigger('click');
      await flushPromises();

      const pedido = salvos(dispatch)[0];
      expect(pedido.working_hours[3]).toMatchObject({
        day_of_week: 3,
        open_hour: 8,
        close_hour: 17,
      });
      expect(
        wrapper.find('[data-cartao-do-horario] [data-salvo]').text()
      ).toContain('Horário salvo');
    });
  });

  describe('atalho e dias mudados', () => {
    const SEG_DIFERENTE = {
      ...CAIXA,
      working_hours: [
        { day_of_week: 0, closed_all_day: true },
        linha(1, 480, 1020),
        ...[2, 3, 4, 5].map(d => linha(d, 540, 1080)),
        { day_of_week: 6, closed_all_day: true },
      ],
    };

    it('com dias mudados e não salvos, o atalho pergunta antes de trocar', async () => {
      const { wrapper, dispatch } = montar({ inbox: SEG_DIFERENTE });
      await wrapper.find('[data-ajustar-por-dia]').trigger('click');
      await wrapper.find('[data-copiar]').trigger('click');
      await wrapper.find('[data-atalho="todos"]').trigger('click');
      await flushPromises();
      expect(salvos(dispatch)).toHaveLength(0);
      // O diálogo vai para o body (Teleport).
      const dialogo = () =>
        [...document.querySelectorAll('dialog')].find(d =>
          d.textContent.includes('Você mudou os dias e não salvou')
        );
      expect(dialogo().textContent).toContain('Se usar Todos os dias');

      // Ficar: nada grava e o que ela mudou continua.
      dialogo().querySelector('[data-seguro]').click();
      await flushPromises();
      expect(salvos(dispatch)).toHaveLength(0);
      expect(wrapper.find('[data-falta-salvar]').exists()).toBe(true);

      // Usar o atalho: grava os 7 dias.
      await wrapper.find('[data-atalho="todos"]').trigger('click');
      dialogo().querySelector('[data-acao]').click();
      await flushPromises();
      expect(salvos(dispatch)[0].working_hours).toHaveLength(7);
      expect(
        salvos(dispatch)[0].working_hours.every(dia => !dia.closed_all_day)
      ).toBe(true);
    });

    it('o erro do salvar dos dias continua à vista com os dias recolhidos', async () => {
      const { wrapper } = montar({
        inbox: SEG_DIFERENTE,
        atualizar: () => Promise.reject(new Error('rede')),
      });
      await wrapper.find('[data-ajustar-por-dia]').trigger('click');
      await wrapper.find('[data-copiar]').trigger('click');
      await wrapper.find('[data-salvar-dias]').trigger('click');
      await flushPromises();
      await wrapper.find('[data-ajustar-por-dia]').trigger('click');
      expect(wrapper.find('[data-bloco-dos-dias]').isVisible()).toBe(false);
      const erro = wrapper.find(
        '[data-cartao-do-horario] [data-erro-ao-salvar]'
      );
      expect(erro.isVisible()).toBe(true);
      expect(erro.find('[data-tentar]').exists()).toBe(true);
    });
  });

  describe('pesquisa de satisfação', () => {
    it('liga com a pergunta e o botão em português, sem os padrões em inglês', async () => {
      const { wrapper, dispatch } = montar();
      // Desligada, é uma linha só: sem balão.
      expect(
        wrapper.find('[data-pesquisa-de-satisfacao] [data-balao]').exists()
      ).toBe(false);
      await wrapper
        .find('[data-pesquisa-de-satisfacao] [data-chave]')
        .trigger('click');
      await flushPromises();
      const pedido = salvos(dispatch)[0];
      expect(pedido.csat_survey_enabled).toBe(true);
      expect(pedido.csat_config).toMatchObject({
        message: 'Como foi o seu atendimento? Toque para responder.',
        button_text: 'Avaliar o atendimento',
        language: 'pt_BR',
      });
    });

    it('no WhatsApp oficial sem modelo, manda a pergunta para a Meta antes de ligar', async () => {
      const { wrapper, dispatch } = montar({
        inbox: { ...CAIXA, channel_type: 'Channel::Whatsapp' },
      });
      await flushPromises();
      // Desligada, nem o aviso da Meta nem o balão aparecem.
      expect(wrapper.find('[data-aviso-do-modelo]').exists()).toBe(false);
      expect(wrapper.find('[data-botao-do-modelo]').exists()).toBe(false);

      await wrapper
        .find('[data-pesquisa-de-satisfacao] [data-chave]')
        .trigger('click');
      await flushPromises();
      // A chave abre a pergunta antes: nada vai para a Meta até a pessoa salvar.
      const pesquisa = wrapper.find('[data-pesquisa-de-satisfacao]');
      expect(pesquisa.find('[data-edicao]').exists()).toBe(true);
      expect(pesquisa.find('[data-salvar-texto]').attributes('label')).toBe(
        'Ligar a pesquisa'
      );
      expect(
        dispatch.mock.calls.some(
          ([acao]) => acao === 'inboxes/createCSATTemplate'
        )
      ).toBe(false);
      await pesquisa.find('textarea').setValue('De 0 a 10, como foi?');
      await pesquisa.find('[data-edicao]').trigger('submit');
      await flushPromises();
      expect(salvos(dispatch)[0].csat_survey_enabled).toBe(true);
      expect(salvos(dispatch)[0].csat_config.message).toBe(
        'De 0 a 10, como foi?'
      );
      const criou = dispatch.mock.calls.find(
        ([acao]) => acao === 'inboxes/createCSATTemplate'
      );
      expect(criou[1].template.language).toBe('pt_BR');
      expect(salvos(dispatch)[0].csat_config.template).toMatchObject({
        name: 'pesquisa_7',
        status: 'PENDING',
      });
    });

    it('tocar em "Ligar a pesquisa" de novo, depois da falha, reusa o modelo que a Meta já recebeu', async () => {
      let vez = 0;
      const atualizar = () => {
        vez += 1;
        return vez === 1
          ? Promise.reject(new Error('rede'))
          : Promise.resolve();
      };
      const { wrapper, dispatch } = montar({
        inbox: { ...CAIXA, channel_type: 'Channel::Whatsapp' },
        atualizar,
      });
      await flushPromises();
      await ligarPesquisa(wrapper);
      await wrapper
        .find('[data-pesquisa-de-satisfacao] [data-edicao]')
        .trigger('submit');
      await flushPromises();

      const criados = dispatch.mock.calls.filter(
        ([acao]) => acao === 'inboxes/createCSATTemplate'
      );
      expect(criados).toHaveLength(1);
      expect(salvos(dispatch)).toHaveLength(2);
      expect(salvos(dispatch)[1].csat_config.template.name).toBe('pesquisa_7');
    });

    it('dois toques em "Ligar a pesquisa" mandam um modelo só', async () => {
      let soltar;
      const { wrapper, dispatch } = montar({
        inbox: { ...CAIXA, channel_type: 'Channel::Whatsapp' },
        criar: () =>
          new Promise(resolve => {
            soltar = () =>
              resolve({
                template: {
                  name: 'pesquisa_7',
                  template_id: 'm1',
                  language: 'pt_BR',
                  status: 'PENDING',
                },
              });
          }),
      });
      await flushPromises();
      await wrapper
        .find('[data-pesquisa-de-satisfacao] [data-chave]')
        .trigger('click');
      await flushPromises();
      const edicao = wrapper.find(
        '[data-pesquisa-de-satisfacao] [data-edicao]'
      );
      await edicao.trigger('submit');
      await edicao.trigger('submit');
      soltar();
      await flushPromises();
      const criados = dispatch.mock.calls.filter(
        ([acao]) => acao === 'inboxes/createCSATTemplate'
      );
      expect(criados).toHaveLength(1);
      expect(salvos(dispatch)).toHaveLength(1);
    });

    it('ligar que falhou: o aviso não tem um segundo "Tentar de novo"; tocar em "Ligar a pesquisa" de novo reusa o modelo', async () => {
      let vez = 0;
      let tela;
      const atualizar = dados => {
        vez += 1;
        if (vez === 1) return Promise.reject(new Error('rede'));
        tela.setProps({ inbox: { ...tela.props('inbox'), ...dados } });
        return Promise.resolve();
      };
      const { wrapper, dispatch } = montar({
        inbox: { ...CAIXA, channel_type: 'Channel::Whatsapp' },
        atualizar,
      });
      tela = wrapper;
      await flushPromises();
      await ligarPesquisa(wrapper);
      const pesquisa = wrapper.find('[data-pesquisa-de-satisfacao]');
      const erro = wrapper.find('[data-erro-ao-salvar]');
      expect(erro.text()).toContain('Não deu para ligar a pesquisa');
      expect(erro.find('[data-tentar]').exists()).toBe(false);
      expect(pesquisa.find('[data-salvar-texto]').attributes('label')).toBe(
        'Ligar a pesquisa'
      );
      await pesquisa.find('[data-edicao]').trigger('submit');
      await flushPromises();
      expect(wrapper.find('[data-erro-ao-salvar]').exists()).toBe(false);
      expect(pesquisa.find('[data-salvar-texto]').exists()).toBe(false);
      const criados = dispatch.mock.calls.filter(
        ([acao]) => acao === 'inboxes/createCSATTemplate'
      );
      expect(criados).toHaveLength(1);
    });

    it('recusada pela Meta: o aviso diz isso junto da chave e "Trocar a pergunta" abre o editor; salvar manda de novo', async () => {
      const { wrapper, dispatch } = montar({
        inbox: {
          ...CAIXA,
          channel_type: 'Channel::Whatsapp',
          csat_survey_enabled: true,
          csat_config: { template: { name: 'pesquisa_7', language: 'pt_BR' } },
        },
        modelo: { template_exists: true, status: 'REJECTED' },
      });
      await flushPromises();
      const pesquisa = wrapper.find('[data-pesquisa-de-satisfacao]');
      expect(pesquisa.find('[data-aviso-do-modelo]').text()).toContain(
        'A Meta não aceitou esta pergunta'
      );
      await pesquisa.find('[data-trocar-a-pergunta]').trigger('click');
      // Com o editor aberto, o aviso segue falando com quem troca, sem o botão.
      const aviso = pesquisa.find('[data-aviso-do-modelo]');
      expect(aviso.text()).toContain('Escreva de outro jeito e salve');
      expect(pesquisa.find('[data-trocar-a-pergunta]').exists()).toBe(false);
      await pesquisa.find('[data-edicao]').trigger('submit');
      await flushPromises();
      expect(
        dispatch.mock.calls.some(
          ([acao]) => acao === 'inboxes/createCSATTemplate'
        )
      ).toBe(true);
    });

    // #3770: o motivo da Meta aparece logo abaixo do título, antes dos botões.
    const recusada = (motivo, extra = {}) =>
      montar({
        inbox: {
          ...CAIXA,
          channel_type: 'Channel::Whatsapp',
          csat_survey_enabled: true,
          csat_config: {
            message: 'Avalie nossa loja e ganhe 10% de desconto!',
            template: { name: 'pesquisa_7' },
          },
        },
        modelo: {
          template_exists: true,
          status: 'REJECTED',
          rejected_reason: motivo,
        },
        ...extra,
      });
    const avisoDe = wrapper =>
      wrapper.find('[data-pesquisa-de-satisfacao] [data-aviso-do-modelo]');

    it('recusada como propaganda, com a pergunta pronta: diz o que houve e aponta para ela, sem mandar escrever', async () => {
      const { wrapper } = recusada('PROMOTIONAL');
      await flushPromises();
      const aviso = avisoDe(wrapper);
      expect(aviso.find('[data-motivo-da-recusa]').text()).toBe(
        'A Meta achou que a pergunta parece propaganda.'
      );
      expect(aviso.find('[data-o-que-fazer]').text()).toBe(
        'Use a pergunta pronta abaixo. A Meta olha de novo.'
      );
      expect(aviso.text()).not.toContain('Deixe só o pedido de nota');
      const html = aviso.html();
      const ordem = [
        'data-motivo-da-recusa',
        'data-o-que-fazer',
        'data-pergunta-pronta',
        'data-usar-pergunta-pronta',
      ].map(marca => html.indexOf(marca));
      expect(ordem).toEqual([...ordem].sort((a, b) => a - b));
    });

    it('recusada já com a pergunta pronta: o motivo diz o que trocar e "Trocar a pergunta" é o caminho', async () => {
      const { wrapper } = montar({
        inbox: {
          ...CAIXA,
          channel_type: 'Channel::Whatsapp',
          csat_survey_enabled: true,
          csat_config: {
            message: 'Como foi o seu atendimento? Toque para responder.',
            template: { name: 'pesquisa_7' },
          },
        },
        modelo: {
          template_exists: true,
          status: 'REJECTED',
          rejected_reason: 'PROMOTIONAL',
        },
      });
      await flushPromises();
      const aviso = avisoDe(wrapper);
      expect(aviso.find('[data-motivo-da-recusa]').text()).toContain(
        'Deixe só o pedido de nota'
      );
      expect(aviso.find('[data-pergunta-pronta]').exists()).toBe(false);
      expect(aviso.find('[data-trocar-a-pergunta]').attributes('label')).toBe(
        'Trocar a pergunta'
      );
    });

    it('a frase da Twilio em inglês fica atrás de "Ver o que a Meta escreveu"', async () => {
      const frase = 'The template contains promotional content';
      const { wrapper } = recusada(frase);
      await flushPromises();
      const aviso = avisoDe(wrapper);
      expect(aviso.find('[data-motivo-da-recusa]').text()).toContain(
        'A Meta só explicou o motivo em inglês'
      );
      expect(aviso.text()).not.toContain(frase);
      await aviso.find('[data-ver-original]').trigger('click');
      expect(aviso.find('[data-original-da-meta]').text()).toContain(frase);
    });

    it('quem só vê lê o motivo como descrição e o que fazer, sem botões', async () => {
      const { wrapper } = recusada('PROMOTIONAL', { papel: 'agent' });
      await flushPromises();
      const aviso = avisoDe(wrapper);
      expect(aviso.find('[data-motivo-da-recusa]').text()).toBe(
        'A Meta achou que a pergunta parece propaganda.'
      );
      expect(aviso.text()).toContain('Mostre este aviso a quem cuida do canal');
      expect(aviso.find('[data-trocar-a-pergunta]').exists()).toBe(false);
      expect(aviso.find('[data-usar-pergunta-pronta]').exists()).toBe(false);
    });

    it('"Usar a pergunta pronta" manda a pergunta padrão à Meta num toque, com o resto como estava', async () => {
      const { wrapper, dispatch } = recusada('PROMOTIONAL');
      await flushPromises();
      const aviso = avisoDe(wrapper);
      expect(aviso.find('[data-pergunta-pronta]').text()).toContain(
        'Como foi o seu atendimento? Toque para responder.'
      );
      await aviso.find('[data-usar-pergunta-pronta]').trigger('click');
      await flushPromises();
      const [, criado] = dispatch.mock.calls.find(
        ([acao]) => acao === 'inboxes/createCSATTemplate'
      );
      expect(criado.template.message).toBe(
        'Como foi o seu atendimento? Toque para responder.'
      );
      const [, gravado] = dispatch.mock.calls.find(
        ([acao]) => acao === 'inboxes/updateInbox'
      );
      expect(gravado.csat_config.message).toBe(
        'Como foi o seu atendimento? Toque para responder.'
      );
      expect(gravado.csat_config.template.name).toBe('pesquisa_7');
    });

    it('recusada sem motivo: fica o texto de sempre, sem linha de motivo', async () => {
      const { wrapper } = montar({
        inbox: {
          ...CAIXA,
          channel_type: 'Channel::Whatsapp',
          csat_survey_enabled: true,
          csat_config: { template: { name: 'pesquisa_7' } },
        },
        modelo: { template_exists: true, status: 'REJECTED' },
      });
      await flushPromises();
      const aviso = wrapper.find(
        '[data-pesquisa-de-satisfacao] [data-aviso-do-modelo]'
      );
      expect(aviso.find('[data-motivo-da-recusa]').exists()).toBe(false);
      expect(aviso.text()).toContain('Escreva de outro jeito e salve');
    });

    it('só a recusa da Meta (422) diz que ela não aceitou; falha de rede ao ligar manda tocar em "Ligar a pesquisa" de novo', async () => {
      const caixa = { ...CAIXA, channel_type: 'Channel::Whatsapp' };
      const recusa = montar({
        inbox: caixa,
        criar: () =>
          Promise.reject(
            Object.assign(new Error('recusada'), { response: { status: 422 } })
          ),
      });
      await flushPromises();
      await ligarPesquisa(recusa.wrapper);
      const erroMeta = recusa.wrapper.find(
        '[data-pesquisa-de-satisfacao] [data-erro-ao-salvar]'
      );
      expect(erroMeta.text()).toContain('A Meta não aceitou');
      expect(erroMeta.find('[data-tentar]').exists()).toBe(false);
      recusa.wrapper.unmount();

      const rede = montar({
        inbox: caixa,
        criar: () => Promise.reject(new Error('rede')),
      });
      await flushPromises();
      await ligarPesquisa(rede.wrapper);
      const erroRede = rede.wrapper.find(
        '[data-pesquisa-de-satisfacao] [data-erro-ao-salvar]'
      );
      // Ao ligar, o botão do editor é o único jeito de tentar de novo: o aviso não traz outro botão azul.
      expect(erroRede.text()).toContain('Ligar a pesquisa, logo abaixo');
      expect(erroRede.find('[data-tentar]').exists()).toBe(false);
      // Cancelou: a pesquisa ficou desligada, como estava, e o aviso que aponta para o botão do editor sai junto.
      const cancelar = rede.wrapper
        .findAll('[data-pesquisa-de-satisfacao] button')
        .find(b => b.attributes('label') === 'Cancelar');
      await cancelar.trigger('click');
      await flushPromises();
      expect(
        rede.wrapper
          .find('[data-pesquisa-de-satisfacao] [data-erro-ao-salvar]')
          .exists()
      ).toBe(false);
    });

    it('salvar a pesquisa sem mudar a pergunta não manda outro modelo à Meta', async () => {
      const { wrapper, dispatch } = montar({
        inbox: {
          ...CAIXA,
          channel_type: 'Channel::Whatsapp',
          csat_survey_enabled: true,
          csat_config: { template: { name: 'pesquisa_7', language: 'pt_BR' } },
        },
        modelo: { template_exists: true, status: 'APPROVED' },
      });
      await flushPromises();
      await wrapper
        .find('[data-pesquisa-de-satisfacao] [data-editar]')
        .trigger('click');
      await wrapper
        .find('[data-pesquisa-de-satisfacao] [data-edicao]')
        .trigger('submit');
      await flushPromises();

      expect(
        dispatch.mock.calls.some(
          ([acao]) => acao === 'inboxes/createCSATTemplate'
        )
      ).toBe(false);
      expect(salvos(dispatch)[0].csat_config.template.name).toBe('pesquisa_7');
    });

    it('no chat do site, a edição escolhe carinhas ou estrelas e em quais conversas perguntar', async () => {
      const { wrapper, dispatch } = montar({
        inbox: {
          ...CAIXA,
          channel_type: 'Channel::WebWidget',
          csat_survey_enabled: true,
          csat_config: { message: 'Gostou?', display_type: 'emoji' },
        },
      });
      const pesquisa = wrapper.find('[data-pesquisa-de-satisfacao]');
      expect(pesquisa.find('[data-carinhas]').exists()).toBe(true);
      // Sem etiqueta é em todas, e a descrição já diz isso.
      expect(pesquisa.find('[data-resumo-do-quando]').exists()).toBe(false);
      await pesquisa.find('[data-editar]').trigger('click');
      await pesquisa.find('[data-edicao]').trigger('submit');
      await flushPromises();
      expect(salvos(dispatch)[0].csat_config).toMatchObject({
        message: 'Gostou?',
        display_type: 'emoji',
        survey_rules: { operator: 'contains', values: [] },
      });
    });
  });
});
