import { flushPromises, mount } from '@vue/test-utils';
import PrimeirosPassosAPI from 'dashboard/api/primeirosPassos';
import onboarding from 'dashboard/i18n/locale/pt_BR/onboardingTrail.json';
import ContaDaOpenAI from '../ContaDaOpenAI.vue';
import { semChaves } from '../usePassoDaChave';

const traduzir = (chave, valores = {}) => {
  const achado = chave
    .split('.')
    .reduce((no, parte) => no?.[parte], onboarding);
  if (typeof achado !== 'string') return chave;
  return Object.entries(valores).reduce(
    (texto, [nome, valor]) => texto.split(`{${nome}}`).join(valor),
    achado
  );
};
vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: traduzir, locale: { value: 'pt_BR' } }),
  I18nT: { props: ['keypath'], template: '<span>{{ keypath }}</span>' },
}));
vi.mock('dashboard/api/primeirosPassos', () => ({
  default: { chave: vi.fn() },
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountId: { value: 7 } }),
}));

const CHAVE = 'sk-proj-1234567890abcdefghij';

describe('ContaDaOpenAI', () => {
  let wrapper;
  const servidor = PrimeirosPassosAPI.chave;

  const abrir = async (props = {}) => {
    wrapper = mount(ContaDaOpenAI, {
      props: { agente: 'Duda', ...props },
      global: { stubs: { Button: false } },
    });
    await flushPromises();
  };
  const passar = async ms => {
    await vi.advanceTimersByTimeAsync(ms);
    await flushPromises();
  };
  const tocar = async rotulo => {
    await wrapper
      .findAll('button')
      .find(botao => botao.text().includes(rotulo))
      .trigger('click');
    await flushPromises();
  };
  const falou = () => wrapper.emitted('fala').at(-1)[0];
  const irAteAChave = async () => {
    await tocar('Abrir a OpenAI');
    await passar(1000);
    await tocar('Já entrei');
    await tocar('Abrir a página do crédito');
    await passar(1000);
    await tocar('Já coloquei');
    await tocar('Abrir a página da chave');
  };

  beforeEach(() => {
    vi.useFakeTimers();
    localStorage.clear();
    servidor.mockReset();
    vi.spyOn(window, 'open').mockReturnValue(null);
  });
  afterEach(() => {
    wrapper.unmount();
    vi.restoreAllMocks();
    vi.useRealTimers();
  });

  it('três passos, e colar basta: confere e continua sozinha', async () => {
    servidor.mockResolvedValue('certa');
    await abrir();
    expect(wrapper.text()).toContain('Passo 1 de 3');
    await irAteAChave();
    expect(window.open.mock.calls.map(([url]) => url)).toEqual([
      'https://platform.openai.com/',
      'https://platform.openai.com/settings/organization/billing/overview',
      'https://platform.openai.com/api-keys',
    ]);

    await wrapper.find('input').setValue(` ${CHAVE} `);
    await passar(500);
    expect(servidor).toHaveBeenCalledWith(CHAVE);
    expect(wrapper.emitted('pronta')).toHaveLength(1);
    expect(wrapper.html()).not.toContain(CHAVE);
  });

  it('o botão cola o que ela copiou e já confere', async () => {
    servidor.mockResolvedValue('certa');
    const readText = vi.fn().mockResolvedValue(`${CHAVE}\n`);
    vi.stubGlobal('navigator', { clipboard: { readText } });
    await abrir();
    await irAteAChave();
    await tocar('Colar a chave');
    expect(servidor).toHaveBeenCalledWith(CHAVE);
    expect(servidor).toHaveBeenCalledTimes(1);
    expect(wrapper.emitted('pronta')).toHaveLength(1);
    vi.unstubAllGlobals();
  });

  it('copiou outra coisa, como uma senha: ela não sai do navegador', async () => {
    const readText = vi.fn().mockResolvedValue('minha-senha-do-email-123');
    vi.stubGlobal('navigator', { clipboard: { readText } });
    await abrir();
    await irAteAChave();
    await tocar('Colar a chave');
    await passar(1000);
    expect(servidor).not.toHaveBeenCalled();
    expect(wrapper.find('[role="alert"]').exists()).toBe(true);
    vi.unstubAllGlobals();
  });

  it('o crédito foi para outra conta: dá para colar outra chave', async () => {
    servidor.mockResolvedValue('sem_credito');
    await abrir({ falta: 'sem_credito' });
    await tocar('Colar outra chave');
    expect(wrapper.text()).toContain('Passo 3 de 3');
    expect(wrapper.find('input').element.value).toBe('');
    servidor.mockClear();
    await passar(20000);
    expect(servidor).not.toHaveBeenCalled();
  });

  it('colou com um texto junto: só a chave é conferida', async () => {
    servidor.mockResolvedValue('certa');
    await abrir();
    await irAteAChave();
    await wrapper.find('input').setValue(`minha chave:“${CHAVE}”,`);
    await passar(1000);
    expect(servidor).toHaveBeenCalledWith(CHAVE);
  });

  it('nenhuma chave fica no texto que segue para o Guia', () => {
    const outra = `${CHAVE}2`;
    expect(semChaves(`uso ${CHAVE}, ou ${outra}?`, '(chave)')).toBe(
      'uso (chave), ou (chave)?'
    );
    expect(semChaves('qual é o preço?', '(chave)')).toBe('qual é o preço?');
  });

  it('colou no campo do Guia: confere do mesmo jeito', async () => {
    servidor.mockResolvedValue('errada');
    await abrir();
    wrapper.vm.colar(CHAVE);
    await flushPromises();
    expect(servidor).toHaveBeenCalledWith(CHAVE);
    expect(wrapper.text()).toContain('Passo 3 de 3');
  });

  it('clicou duas vezes para abrir o site: não pula o passo', async () => {
    await abrir();
    await tocar('Abrir a OpenAI');
    await tocar('Já entrei');
    expect(wrapper.text()).toContain('Passo 1 de 3');
  });

  it('a chave errada: cola de novo ali mesmo', async () => {
    servidor.mockResolvedValueOnce('errada').mockResolvedValue('certa');
    await abrir();
    await irAteAChave();
    await wrapper.find('input').setValue(CHAVE);
    await passar(500);
    expect(wrapper.find('[role="alert"]').text()).toContain('Não deu certo');
    expect(wrapper.find('input').element.value).toBe('');

    await wrapper.find('input').setValue(`${CHAVE}2`);
    await passar(500);
    expect(wrapper.emitted('pronta')).toHaveLength(1);
  });

  it('a rede cai: a chave continua no campo, e tenta de novo sozinha', async () => {
    servidor
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValue('certa');
    await abrir();
    await irAteAChave();
    await wrapper.find('input').setValue(CHAVE);
    await passar(500);
    expect(falou()).toContain('internet');
    expect(wrapper.find('input').element.value).toBe(CHAVE);

    await passar(5000);
    expect(wrapper.emitted('pronta')).toHaveLength(1);
  });

  it('sem crédito: a chave fica guardada e a tela segue sozinha', async () => {
    servidor.mockResolvedValue('sem_credito');
    await abrir();
    await irAteAChave();
    await wrapper.find('input').setValue(CHAVE);
    await passar(500);
    expect(wrapper.text()).toContain('Falta colocar crédito');
    expect(wrapper.text()).toContain('Esperando o crédito entrar');

    servidor.mockResolvedValue('certa');
    await passar(15000);
    expect(servidor).toHaveBeenLastCalledWith();
    expect(wrapper.emitted('pronta')).toHaveLength(1);
  });

  it('voltou outro dia: abre no passo em que parou', async () => {
    await abrir();
    await tocar('Abrir a OpenAI');
    await passar(1000);
    await tocar('Já entrei');
    await tocar('Deixar para depois');
    expect(wrapper.emitted('depois')).toHaveLength(1);
    wrapper.unmount();

    await abrir();
    expect(wrapper.text()).toContain('Passo 2 de 3');
  });

  it('a chave guardada deixou de valer: pede outra', async () => {
    servidor.mockResolvedValue('errada');
    await abrir({ falta: 'sem_credito' });
    expect(wrapper.text()).toContain('Passo 3 de 3');
    expect(falou()).toContain('Copie a chave inteira');
  });
});
