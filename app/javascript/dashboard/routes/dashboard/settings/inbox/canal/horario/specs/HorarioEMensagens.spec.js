// #3669 — a parte "Horário e mensagens": chave salva na hora com "Salvo · Desfazer", texto salva no botão, erro no
// próprio cartão com "Tentar de novo", modo só ver e a pesquisa de satisfação (com o modelo da Meta no WhatsApp).
import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import { withFullI18n } from 'test-i18n';
import HorarioEMensagens from '../HorarioEMensagens.vue';

withFullI18n('pt_BR');
Element.prototype.scrollIntoView = () => {};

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
      'accounts/isFeatureEnabledonAccount': () => () => true,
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
        'router-link': {
          props: ['to'],
          template: '<a :data-to="to.name"><slot /></a>',
        },
      },
    },
  });
  return { wrapper, dispatch };
};

const salvos = dispatch =>
  dispatch.mock.calls
    .filter(([acao]) => acao === 'inboxes/updateInbox')
    .map(([, dados]) => dados);

describe('HorarioEMensagens', () => {
  afterEach(() => {
    document.body.innerHTML = '';
    quemAtende.daCaixa.mockReset();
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

  it('sem horário, a mensagem de fora do horário diz por quê e leva à chave do horário, com os dias à vista', async () => {
    Element.prototype.scrollIntoView = vi.fn();
    const { wrapper, dispatch } = montar({
      inbox: { ...CAIXA, working_hours_enabled: false },
    });
    expect(wrapper.find('[data-se-ligar]').exists()).toBe(true);
    expect(wrapper.findAll('[data-dia]')).toHaveLength(7);
    const fora = wrapper.find('[data-fora-do-horario]');
    expect(fora.find('[data-chave]').attributes('disabled')).toBeDefined();
    expect(fora.find('[data-precisa-do-horario]').text()).toContain(
      'só vai com o horário da equipe ligado'
    );

    await fora.find('[data-ligar-horario]').trigger('click');
    await flushPromises();
    expect(salvos(dispatch)).toHaveLength(0);
    const cartao = wrapper.find('[data-cartao-do-horario]');
    expect(document.activeElement).toBe(cartao.find('h3').element);
    expect(cartao.classes()).toContain('ring-n-blue-8');

    // Com o horário desligado, o botão dos dias liga o horário com eles, em vez de só gravar os dias.
    const botao = cartao.find('[data-salvar-dias]');
    expect(botao.attributes('label')).toBe('Ligar com este horário');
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
    it('desligar o horário salva na hora e diz que o canal atende a qualquer hora', async () => {
      const { wrapper, dispatch } = montar();
      await wrapper.find('[data-chave-do-horario]').trigger('click');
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

  describe('pesquisa de satisfação', () => {
    it('liga com a pergunta e o botão em português, sem os padrões em inglês', async () => {
      const { wrapper, dispatch } = montar();
      expect(wrapper.find('[data-link]').exists()).toBe(true);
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
      expect(
        wrapper
          .find('[data-aviso-do-modelo]')
          .attributes('data-aviso-do-modelo')
      ).toBe('SEM_MODELO');
      expect(wrapper.find('[data-botao-do-modelo]').text()).toBe(
        'Avaliar o atendimento'
      );

      await wrapper
        .find('[data-pesquisa-de-satisfacao] [data-chave]')
        .trigger('click');
      await flushPromises();
      const criou = dispatch.mock.calls.find(
        ([acao]) => acao === 'inboxes/createCSATTemplate'
      );
      expect(criou[1].template.language).toBe('pt_BR');
      expect(salvos(dispatch)[0].csat_config.template).toMatchObject({
        name: 'pesquisa_7',
        status: 'PENDING',
      });
    });

    it('no "Tentar de novo", reusa o modelo que a Meta já recebeu', async () => {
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
      await wrapper
        .find('[data-pesquisa-de-satisfacao] [data-chave]')
        .trigger('click');
      await flushPromises();
      await wrapper.find('[data-tentar]').trigger('click');
      await flushPromises();

      const criados = dispatch.mock.calls.filter(
        ([acao]) => acao === 'inboxes/createCSATTemplate'
      );
      expect(criados).toHaveLength(1);
      expect(salvos(dispatch)).toHaveLength(2);
      expect(salvos(dispatch)[1].csat_config.template.name).toBe('pesquisa_7');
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
        'A Meta recusou a pergunta'
      );
      await pesquisa.find('[data-trocar-a-pergunta]').trigger('click');
      // Com o editor aberto, o aviso segue falando com quem troca, sem o botão.
      const aviso = pesquisa.find('[data-aviso-do-modelo]');
      expect(aviso.text()).toContain('Troque o texto da pergunta e salve');
      expect(pesquisa.find('[data-trocar-a-pergunta]').exists()).toBe(false);
      await pesquisa.find('[data-edicao]').trigger('submit');
      await flushPromises();
      expect(
        dispatch.mock.calls.some(
          ([acao]) => acao === 'inboxes/createCSATTemplate'
        )
      ).toBe(true);
    });

    it('só a recusa da Meta (422) diz que ela não aceitou; falha de rede tem Tentar de novo', async () => {
      const caixa = { ...CAIXA, channel_type: 'Channel::Whatsapp' };
      const recusa = montar({
        inbox: caixa,
        criar: () =>
          Promise.reject(
            Object.assign(new Error('recusada'), { response: { status: 422 } })
          ),
      });
      await flushPromises();
      await recusa.wrapper
        .find('[data-pesquisa-de-satisfacao] [data-chave]')
        .trigger('click');
      await flushPromises();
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
      await rede.wrapper
        .find('[data-pesquisa-de-satisfacao] [data-chave]')
        .trigger('click');
      await flushPromises();
      const erroRede = rede.wrapper.find(
        '[data-pesquisa-de-satisfacao] [data-erro-ao-salvar]'
      );
      expect(erroRede.text()).toContain('Nada mudou');
      expect(erroRede.find('[data-tentar]').exists()).toBe(true);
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
