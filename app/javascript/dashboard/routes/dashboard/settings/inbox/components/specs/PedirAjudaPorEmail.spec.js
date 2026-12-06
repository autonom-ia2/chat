import { mount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import PedirAjudaPorEmail from '../PedirAjudaPorEmail.vue';

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: vi.fn() }));
vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) =>
      params
        ? `${key.split('.').pop()}[${Object.values(params).join('/')}]`
        : key.split('.').pop(),
  }),
}));
const push = vi.fn();
vi.mock('vue-router', () => ({
  useRouter: () => ({ push }),
  useRoute: () => ({ params: { accountId: '3' } }),
}));

const ENDERECO = 'equipe@exemplo.test';
const contas = {
  3: { id: 3, name: 'Loja Exemplo' },
  4: { id: 4, name: 'Conta Vizinha' },
};

const montar = (props = {}, endereco = ENDERECO) =>
  mount(PedirAjudaPorEmail, {
    props: { caso: 'other_account', label: 'Pedir ajuda', ...props },
    slots: { default: '<button data-outro>Outro passo</button>' },
    global: {
      stubs: {
        NextButton: {
          props: ['label'],
          emits: ['click'],
          template: '<button @click="$emit(\'click\')">{{ label }}</button>',
        },
      },
      plugins: [
        createStore({
          getters: {
            'globalConfig/get': () => ({
              whatsappConnectionHelpEmail: endereco,
            }),
            getCurrentUser: () => ({
              name: 'Ana Silva',
              available_name: 'Ana',
            }),
            'accounts/getAccount': () => id => contas[id],
          },
        }),
      ],
    },
  });

// O que o aplicativo de e-mail recebe: endereço, assunto e corpo, já decodificados.
const emailAberto = () => {
  // Em outra aba: o e-mail no navegador não toma o lugar desta tela.
  const [url, alvo] = window.open.mock.calls.at(-1);
  expect(alvo).toBe('_blank');
  const [endereco, consulta] = url.replace('mailto:', '').split('?');
  const campos = Object.fromEntries(
    consulta.split('&').map(par => {
      const [chave, valor] = par.split('=');
      return [chave, decodeURIComponent(valor)];
    })
  );
  return { url, endereco, ...campos };
};

beforeEach(() => {
  vi.clearAllMocks();
  window.open = vi.fn();
});

describe('#3407 frente D: pedir ajuda por e-mail', () => {
  it('abre o e-mail da pessoa para a nossa equipe, com conta, caixa, número, caso e quem pede', async () => {
    const wrapper = montar({
      numero: '+55 11 90000-0001',
      caixa: { id: 12, name: 'Vendas' },
    });
    await wrapper.get('[data-pedir-ajuda]').trigger('click');

    const email = emailAberto();
    expect(email.endereco).toBe(ENDERECO);
    expect(email.subject).toBe('ASSUNTO[+5511900000001/3]');
    expect(email.body.split('\r\n')).toEqual([
      'INTRO',
      '',
      'CASO_OUTRA_CONTA',
      'CONTA[Loja Exemplo/3]',
      'CAIXA[Vendas/12]',
      'NUMERO[+5511900000001]',
      'QUEM[Ana]',
    ]);
    // O "+" do número chega como %2B: sem isso, o aplicativo de e-mail o troca por espaço.
    expect(email.url).toContain('%2B5511900000001');
    expect(email.url).not.toContain('+55');
    expect(push).not.toHaveBeenCalled();
  });

  it('outra conta: o e-mail não diz qual é a outra conta, só a de quem pede', async () => {
    const wrapper = montar({ numero: '5511900000001' });
    await wrapper.get('[data-pedir-ajuda]').trigger('click');

    expect(emailAberto().body).not.toContain('Conta Vizinha');
  });

  it('outro sistema, na criação: diz o caso e que a caixa ainda não existe', async () => {
    const wrapper = montar({ caso: 'outside', numero: '5511900000001' });
    await wrapper.get('[data-pedir-ajuda]').trigger('click');

    const linhas = emailAberto().body.split('\r\n');
    expect(linhas).toContain('CASO_OUTRO_SISTEMA');
    expect(linhas).toContain('SEM_CAIXA');
  });

  it('o e-mail pode não abrir: o endereço fica escrito, com o botão de copiar e o que mandar', async () => {
    const wrapper = montar({ numero: '5511900000001' });
    const caixa = wrapper.get('[data-endereco-da-equipe]');

    expect(caixa.get('[data-endereco]').text()).toBe(ENDERECO);
    // Na tela, o número como se lê, sem quebrar no meio da linha.
    expect(caixa.text()).toContain(
      'SE_NAO_ABRIR[+55\u00a011\u00a090000\u20110001]'
    );
    await caixa.get('[data-copiar-endereco]').trigger('click');
    await flushPromises();
    expect(copyTextToClipboard).toHaveBeenCalledWith(ENDERECO);
    expect(caixa.get('[data-copiar-endereco]').text()).toContain('COPIADO');
  });

  it('depois do toque: diz que o e-mail abriu com a mensagem pronta, e o Copiar fica à mão se nada abriu', async () => {
    const wrapper = montar({ numero: '5511900000001' }, ENDERECO);
    expect(wrapper.get('[data-pedir-ajuda]').text()).toContain('BOTAO');
    await wrapper.get('[data-pedir-ajuda]').trigger('click');
    await flushPromises();

    const caixa = wrapper.get('[data-endereco-da-equipe]');
    expect(caixa.attributes('data-tocou')).toBe('true');
    expect(caixa.text()).toContain('DEPOIS_DO_TOQUE');
    expect(caixa.text()).not.toContain('SE_NAO_ABRIR');
  });

  it('o navegador não deixa copiar: diz para selecionar o endereço, que continua escrito', async () => {
    copyTextToClipboard.mockRejectedValueOnce(new Error('negado'));
    const wrapper = montar({ numero: '5511900000001' });
    await wrapper.get('[data-copiar-endereco]').trigger('click');
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('NAO_COPIOU');
    expect(wrapper.get('[data-endereco]').text()).toBe(ENDERECO);
  });

  it('sem o endereço da equipe nesta instalação: abre a Central de Ajuda, sem endereço na tela', async () => {
    const wrapper = montar({ numero: '5511900000001' }, '');
    expect(wrapper.get('[data-pedir-ajuda]').text()).toContain('Pedir ajuda');

    expect(wrapper.find('[data-endereco-da-equipe]').exists()).toBe(false);
    await wrapper.get('[data-pedir-ajuda]').trigger('click');
    expect(window.open).not.toHaveBeenCalled();
    expect(push).toHaveBeenCalledWith({
      name: 'central_de_ajuda',
      params: { accountId: '3' },
    });
  });

  it('o outro passo da tela fica ao lado do botão', () => {
    expect(montar().find('[data-outro]').exists()).toBe(true);
  });
});
