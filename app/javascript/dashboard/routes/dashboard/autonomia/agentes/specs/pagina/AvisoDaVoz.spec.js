import { mount, flushPromises } from '@vue/test-utils';
import AvisoDaVoz from '../../components/pagina/AvisoDaVoz.vue';

// #3622 — a voz acompanha o nome. O aviso da página: 'trocou' informa ("Entendi" tira o aviso, "Voltar" desfaz a troca);
// 'perguntar' tem duas saídas, e as duas gravam a escolha da pessoa. Falha: o aviso fica, com "Tentar de novo".
const dispatch = vi.fn();
const alerta = vi.fn();
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: (...a) => alerta(...a) }));

const NS = 'AGENTS.JORNADA.PAGINA.VOZ_DO_NOME';

const BOTAO = {
  props: ['carregando'],
  emits: ['click'],
  template:
    '<button v-bind="$attrs" @click="$emit(\'click\')"><slot /></button>',
};

// O i18n vazio dos testes não desenha os slots do I18nT: este mostra a chave e o link.
const I18N_T = {
  props: ['keypath'],
  template: '<p v-bind="$attrs">{{ keypath }}<slot name="acao" /></p>',
};

const montar = (voz, extra = {}) =>
  mount(AvisoDaVoz, {
    props: { agente: { id: 30, voz }, nome: 'Victor', ...extra },
    global: { stubs: { AgenteBotao: BOTAO, I18nT: I18N_T } },
  });

describe('AvisoDaVoz (#3622)', () => {
  beforeEach(() => {
    dispatch.mockReset();
    dispatch.mockResolvedValue({});
    alerta.mockReset();
  });

  it('sem aviso, não mostra nada', () => {
    const wrapper = montar({ genero: 'feminina', origem: 'nome', aviso: null });
    expect(wrapper.find('[data-linha="voz-do-nome"]').exists()).toBe(false);
  });

  it('voz que mudou com o nome: informa, e "Entendi" só tira o aviso', async () => {
    const wrapper = montar({
      genero: 'masculina',
      origem: 'nome',
      aviso: { tipo: 'trocou', voz: 'masculina' },
    });

    expect(wrapper.text()).toContain(`${NS}.TITULO_TROCOU`);
    expect(wrapper.get('[data-texto-voz]').text()).toBe(`${NS}.TROCOU`);
    expect(wrapper.find('[data-trocar-voz]').exists()).toBe(false);

    await wrapper.get('[data-entendi-voz]').trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
      id: 30,
      config: { voz_aviso: null },
    });
    expect(alerta).not.toHaveBeenCalled();
  });

  it('voz que mudou com o nome: "Voltar" grava a voz de antes como escolha da pessoa', async () => {
    const wrapper = montar({
      genero: 'masculina',
      origem: 'nome',
      aviso: { tipo: 'trocou', voz: 'masculina' },
    });

    expect(wrapper.get('[data-voltar-voz]').text()).toBe(`${NS}.VOLTAR`);
    await wrapper.get('[data-voltar-voz]').trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
      id: 30,
      config: { voice: 'feminina' },
    });
    expect(alerta).toHaveBeenCalledWith(`${NS}.TROCADA`);
  });

  it('"Entendi" que falha esconde o aviso na tela, sem erro', async () => {
    dispatch.mockRejectedValueOnce(new Error('rede'));
    const wrapper = montar({
      genero: 'masculina',
      origem: 'nome',
      aviso: { tipo: 'trocou', voz: 'masculina' },
    });

    await wrapper.get('[data-entendi-voz]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-linha="voz-do-nome"]').exists()).toBe(false);
  });

  it('o mesmo aviso relido não desfaz o "Entendi" escondido; um aviso novo aparece', async () => {
    dispatch.mockRejectedValueOnce(new Error('rede'));
    const trocou = { tipo: 'trocou', voz: 'masculina' };
    const wrapper = montar({
      genero: 'masculina',
      origem: 'nome',
      aviso: trocou,
    });
    await wrapper.get('[data-entendi-voz]').trigger('click');
    await flushPromises();

    const agente = voz => ({ id: 30, voz });
    await wrapper.setProps({
      agente: agente({
        genero: 'masculina',
        origem: 'nome',
        aviso: { ...trocou },
      }),
    });
    expect(wrapper.find('[data-linha="voz-do-nome"]').exists()).toBe(false);

    await wrapper.setProps({
      agente: agente({ genero: 'masculina', origem: 'nome', aviso: null }),
    });
    await wrapper.setProps({
      agente: agente({
        genero: 'feminina',
        origem: 'nome',
        aviso: { tipo: 'trocou', voz: 'feminina' },
      }),
    });
    expect(wrapper.find('[data-linha="voz-do-nome"]').exists()).toBe(true);
  });

  it('voz escolhida pela pessoa: pergunta, e trocar grava a voz sugerida', async () => {
    const wrapper = montar({
      genero: 'feminina',
      origem: 'pessoa',
      aviso: { tipo: 'perguntar', voz: 'masculina' },
    });

    expect(wrapper.get('[data-texto-voz]').text()).toBe(`${NS}.PERGUNTAR`);
    await wrapper.get('[data-trocar-voz]').trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
      id: 30,
      config: { voice: 'masculina' },
    });
    expect(alerta).toHaveBeenCalledWith(`${NS}.TROCADA`);
  });

  it('manter grava a voz de hoje como escolha da pessoa', async () => {
    const wrapper = montar({
      genero: 'feminina',
      origem: 'pessoa',
      aviso: { tipo: 'perguntar', voz: 'masculina' },
    });

    await wrapper.get('[data-manter-voz]').trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledWith('autonomiaAgents/update', {
      id: 30,
      config: { voice: 'feminina' },
    });
  });

  it('falha ao gravar: o aviso fica, com o erro e "Tentar de novo", que repete a mesma escolha', async () => {
    dispatch.mockRejectedValueOnce(new Error('rede'));
    const wrapper = montar({
      genero: 'feminina',
      origem: 'pessoa',
      aviso: { tipo: 'perguntar', voz: 'masculina' },
    });

    await wrapper.get('[data-trocar-voz]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-linha="voz-do-nome"]').exists()).toBe(true);
    expect(wrapper.text()).toContain(`${NS}.ERRO_TITULO`);
    expect(alerta).not.toHaveBeenCalled();

    await wrapper.get('[role="alert"] button').trigger('click');
    await flushPromises();

    expect(dispatch).toHaveBeenCalledTimes(2);
    expect(dispatch).toHaveBeenLastCalledWith('autonomiaAgents/update', {
      id: 30,
      config: { voice: 'masculina' },
    });
    expect(wrapper.text()).not.toContain(`${NS}.ERRO_TITULO`);
  });

  const duasFalhas = async extra => {
    dispatch.mockRejectedValue(new Error('rede'));
    const wrapper = montar(
      {
        genero: 'feminina',
        origem: 'pessoa',
        aviso: { tipo: 'perguntar', voz: 'masculina' },
      },
      extra
    );
    await wrapper.get('[data-trocar-voz]').trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain(`${NS}.ERRO_GARANTIA`);
    expect(wrapper.find('[data-caminho-voz]').exists()).toBe(false);
    await wrapper.get('[role="alert"] button').trigger('click');
    await flushPromises();
    return wrapper;
  };

  it('na segunda falha seguida, o erro leva ao Mudar conversando com o que escrever', async () => {
    const wrapper = await duasFalhas({ podeMudar: true });

    expect(wrapper.get('[data-caminho-voz]').text()).toContain(
      `${NS}.ERRO_CAMINHO`
    );
    await wrapper.get('[data-ir-mudar]').trigger('click');
    expect(wrapper.emitted('mudar')).toHaveLength(1);
  });

  it('sem Mudar conversando (contratado, manual), a segunda falha diz que o aviso espera', async () => {
    const wrapper = await duasFalhas();

    expect(wrapper.find('[data-ir-mudar]').exists()).toBe(false);
    expect(wrapper.get('[data-caminho-voz]').text()).toContain(
      `${NS}.ERRO_ESPERA`
    );
  });

  it('o título do aviso vai para a região viva, para o leitor de tela anunciar', () => {
    const wrapper = montar({
      genero: 'masculina',
      origem: 'nome',
      aviso: { tipo: 'trocou', voz: 'masculina' },
    });
    expect(wrapper.get('[aria-live="polite"]').text()).toBe(
      `${NS}.TITULO_TROCOU`
    );
  });
});
