import { mount } from '@vue/test-utils';
import GuideAoVivo from '../GuideAoVivo.vue';

vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const montar = andamento =>
  mount(GuideAoVivo, {
    props: { andamento },
    global: {
      mocks: { $t: key => key },
      directives: {
        dompurifyHtml: (el, { value }) => {
          el.innerHTML = value;
        },
      },
      stubs: { teleport: true },
    },
  });
const passo = async (wrapper, andamento, ms) => {
  await wrapper.setProps({ andamento });
  await vi.advanceTimersByTimeAsync(ms);
};
const frase = wrapper => wrapper.find('[data-etapa]').text();

describe('GuideAoVivo', () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  it('diz o que está sendo lido, e nunca o nome técnico', async () => {
    const wrapper = montar(null);
    expect(frase(wrapper)).toBe('AUTONOMIA_GUIDE.THINKING');

    await passo(wrapper, { etapa: 'ler_da_conta', sobre: 'crm/cards/9' }, 1000);
    expect(frase(wrapper)).toBe('AUTONOMIA_GUIDE.STEP.READ_FUNNEL');

    await passo(wrapper, { etapa: 'ler_da_conta', sobre: 'algo_novo' }, 1000);
    expect(frase(wrapper)).toBe('AUTONOMIA_GUIDE.STEP.READ_ACCOUNT');
  });

  it('cada frase fica 1 segundo, e a última é a que vale', async () => {
    const wrapper = montar({ etapa: 'ler_anexo' });

    await passo(wrapper, { etapa: 'ler_pagina' }, 100);
    await passo(wrapper, { etapa: 'juntando' }, 100);
    expect(frase(wrapper)).toBe('AUTONOMIA_GUIDE.STEP.READ_ATTACHMENT');

    await vi.advanceTimersByTimeAsync(800);
    expect(frase(wrapper)).toBe('AUTONOMIA_GUIDE.STEP.PUT_TOGETHER');
  });

  it('o texto surge correndo no lugar da etapa, e avisa que cresceu', async () => {
    const wrapper = montar({ etapa: 'juntando' });

    const texto = 'Você tem 12 conversas abertas hoje, e 3 delas esperam você.';
    await passo(wrapper, { texto }, 0);
    expect(wrapper.find('[data-etapa]').exists()).toBe(false);
    const comeco = wrapper.find('[data-trecho]').text();
    expect(comeco.length).toBeGreaterThan(0);
    expect(comeco.length).toBeLessThan(texto.length);

    await vi.advanceTimersByTimeAsync(1000);
    expect(wrapper.find('[data-trecho]').text()).toBe(texto);
    expect(wrapper.find('[data-etapa-falada]').text()).toBe('');
    expect(wrapper.emitted('cresceu').length).toBeGreaterThan(1);
  });
});
