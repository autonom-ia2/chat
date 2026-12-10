import { mount, flushPromises } from '@vue/test-utils';
import ConectarNumero from '../ConectarNumero.vue';
import WhatsappDoCelularPorta from '../WhatsappDoCelularPorta.vue';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import { criarLoja, global } from './apoio';

// #3651 — Conectar, parte 1: o número. O canal nasce no "Continuar"; o que não deixa criar fica na tela, colado no que
// precisa de conserto e com o botão que resolve. Flag desligada: o formulário de sempre.

vi.mock('vue-i18n', async () => {
  const { traduzir } = await import('./apoio');
  return { useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }) };
});

const { rota, push, replace, abrirEmail } = vi.hoisted(() => ({
  rota: {
    name: 'settings_inboxes_page_channel',
    params: { accountId: '7', sub_page: 'whatsapp_api' },
    query: {},
  },
  push: vi.fn(),
  replace: vi.fn(),
  abrirEmail: vi.fn(),
}));
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ push, replace }),
}));
vi.mock('dashboard/api/wahaInbox', () => ({ default: { create: vi.fn() } }));
vi.mock('../../adicionar/abrirEmail', () => ({
  abrirEmail: endereco => abrirEmail(endereco),
}));

const CampoDeTelefone = {
  props: ['modelValue', 'erro'],
  emits: ['update:modelValue'],
  template:
    '<div><input data-numero-do-telefone :value="modelValue" @input="$emit(\'update:modelValue\', $event.target.value)" /><span data-erro-do-telefone>{{ erro }}</span></div>',
};

const estado = { flag: true, endereco: '' };
const montar = (componente = ConectarNumero, acoes = {}) =>
  mount(componente, {
    attachTo: document.body,
    global: global(criarLoja(estado, acoes), {
      CampoDeTelefone,
      WhatsappApi: { template: '<div data-formulario-antigo />' },
    }),
  });

const NUMERO = '+5511900000001';
const preencher = async (wrapper, { nome = 'Vendas' } = {}) => {
  await wrapper.find('[data-numero-do-telefone]').setValue(NUMERO);
  if (nome) await wrapper.find('[data-nome-do-canal] input').setValue(nome);
};
const continuar = async wrapper => {
  await wrapper.find('form').trigger('submit');
  await flushPromises();
};
const recusa = codigo => ({ response: { data: { error: codigo } } });

describe('ConectarNumero', () => {
  beforeEach(() => {
    estado.flag = true;
    estado.endereco = '';
    estado.contaCarregada = true;
    replace.mockClear();
    push.mockClear();
    abrirEmail.mockClear();
    WahaInboxAPI.create.mockReset();
  });

  it('mostra os três passos, sem "Caixa de Entrada", e volta para a escolha do canal', () => {
    const wrapper = montar();
    expect(wrapper.find('h1').text()).toBe('Vamos conectar o seu WhatsApp');
    expect(wrapper.find('[data-trilho]').text()).toContain('Conectar');
    expect(wrapper.find('[data-passo="agora"]').text()).toContain('Conectar');
    expect(wrapper.find('[data-passo-no-celular]').text()).toBe(
      'Passo 1 de 3 · Conectar'
    );
    expect(wrapper.text()).not.toContain('Caixa');
    expect(
      JSON.parse(wrapper.find('[data-voltar]').attributes('data-to')).name
    ).toBe('settings_inbox_new');
  });

  it('cria o canal e segue para o QR Code, sem deixar o formulário no "voltar" do navegador', async () => {
    WahaInboxAPI.create.mockResolvedValue({ data: { id: 42 } });
    const wrapper = montar();
    await preencher(wrapper);
    await continuar(wrapper);
    expect(WahaInboxAPI.create).toHaveBeenCalledWith({
      phone: NUMERO,
      name: 'Vendas',
      aiAgent: false,
    });
    expect(replace).toHaveBeenCalledWith({
      name: 'settings_inboxes_conectar',
      params: { accountId: '7', inbox_id: 42 },
      query: {},
    });
  });

  it('com agente de IA, o nome some, o canal leva o número e a escolha segue no endereço', async () => {
    WahaInboxAPI.create.mockResolvedValue({ data: { id: 42 } });
    const wrapper = montar();
    await wrapper.find('[data-modo="IA"] input').setValue(true);
    expect(wrapper.find('[data-nome-do-canal]').exists()).toBe(false);
    expect(wrapper.find('[data-nome-com-ia]').exists()).toBe(true);
    await preencher(wrapper, { nome: '' });
    await continuar(wrapper);
    expect(WahaInboxAPI.create).toHaveBeenCalledWith({
      phone: NUMERO,
      name: NUMERO,
      aiAgent: true,
    });
    expect(replace.mock.calls[0][0].query).toEqual({ ia: '1' });
  });

  it('sem número ou sem nome, diz o que falta e não cria nada', async () => {
    const wrapper = montar();
    await continuar(wrapper);
    expect(wrapper.find('[data-erro-do-telefone]').text()).toContain(
      'Digite o número do WhatsApp inteiro'
    );
    expect(wrapper.find('[data-nome-do-canal]').text()).toContain(
      'Dê um nome ao canal'
    );
    expect(WahaInboxAPI.create).not.toHaveBeenCalled();
  });

  it('número que o servidor recusa: o erro fica colado no campo, e dá para continuar depois de corrigir', async () => {
    WahaInboxAPI.create.mockRejectedValue(recusa('invalid_phone'));
    const wrapper = montar();
    await preencher(wrapper);
    await continuar(wrapper);
    expect(wrapper.find('[data-erro-do-telefone]').text()).toContain(
      'Este número não é válido'
    );
    expect(wrapper.find('[data-continuar]').exists()).toBe(true);
  });

  it('número que já tem canal nesta conta: abre o canal que existe ou troca o número', async () => {
    WahaInboxAPI.create.mockResolvedValue({
      data: { id: 9, name: 'Loja Centro', existing: true },
    });
    const wrapper = montar();
    await preencher(wrapper);
    await continuar(wrapper);
    const aviso = wrapper.find('[data-em-uso="this_account"]');
    expect(aviso.text()).toContain('Este número já tem um canal: Loja Centro');
    expect(wrapper.find('[data-continuar]').exists()).toBe(false);
    expect(replace).not.toHaveBeenCalled();

    await aviso.find('[data-abrir-existente]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'settings_inbox_show',
      params: { accountId: '7', inboxId: 9, tab: 'connection' },
    });

    await aviso.find('[data-usar-outro]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-em-uso]').exists()).toBe(false);
    expect(document.activeElement).toBe(
      wrapper.find('[data-numero-do-telefone]').element
    );
  });

  it.each([
    ['phone_in_another_account', 'other_account', 'canal de outra conta'],
    [
      'phone_in_use_outside',
      'outside',
      'ligado em outro programa de atendimento',
    ],
  ])(
    'número preso (%s): diz onde ele está, pede ajuda com o número escrito e deixa tentar de novo',
    async (codigo, caso, titulo) => {
      estado.endereco = 'ajuda@exemplo.test';
      WahaInboxAPI.create.mockRejectedValue(recusa(codigo));
      const wrapper = montar();
      await preencher(wrapper);
      await continuar(wrapper);
      const aviso = wrapper.find(`[data-em-uso="${caso}"]`);
      expect(aviso.text()).toContain(titulo);
      expect(aviso.text()).not.toContain('caixa');

      await aviso.find('[data-pedir-ajuda]').trigger('click');
      const email = decodeURIComponent(abrirEmail.mock.calls[0][0]);
      expect(email).toContain('mailto:ajuda@exemplo.test');
      expect(email).toContain('Conta: Loja (número 7)');
      expect(email).toContain(`Número do WhatsApp: ${NUMERO}`);
      expect(wrapper.find('[data-endereco-da-ajuda]').exists()).toBe(true);

      WahaInboxAPI.create.mockResolvedValue({ data: { id: 42 } });
      await aviso.find('[data-tentar-de-novo]').trigger('click');
      await flushPromises();
      expect(replace).toHaveBeenCalled();
    }
  );

  it('conta sem o WhatsApp do celular ligado: o aviso fica na tela com o pedido à equipe', async () => {
    WahaInboxAPI.create.mockRejectedValue(recusa('integration_not_configured'));
    const wrapper = montar();
    await preencher(wrapper);
    await continuar(wrapper);
    const aviso = wrapper.find('[data-falha="NAO_LIGADO"]');
    expect(aviso.text()).toContain(
      'ainda não tem o WhatsApp do celular liberado'
    );
    // Sem e-mail da equipe na instalação, não promete resposta por e-mail: leva à Central de Ajuda.
    expect(aviso.text()).not.toContain('e-mail');
    await aviso.find('[data-pedir-ajuda]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'central_de_ajuda',
      params: { accountId: '7' },
    });
    // Depois que a equipe liga, o mesmo número tenta de novo sem precisar mexer no campo.
    WahaInboxAPI.create.mockResolvedValue({ data: { id: 42 } });
    await aviso.find('[data-tentar-de-novo]').trigger('click');
    await flushPromises();
    expect(replace).toHaveBeenCalled();
  });

  it.each([
    ['engine_unavailable', 'SISTEMA_FORA', 'sistema de conexão não respondeu'],
    ['qualquer_outro', 'NAO_CRIOU', 'Não deu para criar o canal agora'],
  ])(
    'falha de passagem (%s): o aviso fica, o que foi digitado continua e o Continuar tenta de novo',
    async (codigo, falha, titulo) => {
      WahaInboxAPI.create.mockRejectedValue(recusa(codigo));
      const wrapper = montar();
      await preencher(wrapper);
      await continuar(wrapper);
      expect(wrapper.find(`[data-falha="${falha}"]`).text()).toContain(titulo);
      expect(wrapper.find('[data-nome-do-canal] input').element.value).toBe(
        'Vendas'
      );
      WahaInboxAPI.create.mockResolvedValue({ data: { id: 42 } });
      await continuar(wrapper);
      expect(replace).toHaveBeenCalled();
    }
  );
});

describe('WhatsappDoCelularPorta', () => {
  beforeEach(() => {
    estado.contaCarregada = true;
  });

  it('com a flag ligada, a jornada nova; desligada, o formulário de sempre', () => {
    estado.flag = true;
    expect(
      montar(WhatsappDoCelularPorta).find('[data-conectar-numero]').exists()
    ).toBe(true);
    estado.flag = false;
    const antiga = montar(WhatsappDoCelularPorta);
    expect(antiga.find('[data-formulario-antigo]').exists()).toBe(true);
    expect(antiga.find('[data-conectar-numero]').exists()).toBe(false);
  });

  it('antes de a conta chegar (F5), nenhum dos dois; se ela não chega, diz isso e busca de novo', async () => {
    estado.contaCarregada = false;
    const buscarConta = vi.fn();
    const wrapper = montar(WhatsappDoCelularPorta, {
      'accounts/get': buscarConta,
    });
    expect(wrapper.find('[data-formulario-antigo]').exists()).toBe(false);
    expect(wrapper.find('[data-conectar-numero]').exists()).toBe(false);
    expect(wrapper.find('[data-conta-nao-carregou]').exists()).toBe(false);
    await flushPromises();
    await wrapper.find('[data-buscar-conta]').trigger('click');
    expect(buscarConta).toHaveBeenCalledTimes(2);
  });
});
