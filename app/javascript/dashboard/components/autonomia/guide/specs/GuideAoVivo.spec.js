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

  it('o que o Guia contou aparece no lugar do passo, e a próxima fala troca', async () => {
    const fala = 'Vou olhar as vendas perdidas deste mês.';
    const wrapper = montar({ fala, etapa: 'ler_da_conta', sobre: 'crm/cards' });
    expect(frase(wrapper)).toBe(fala);

    await passo(wrapper, { fala, etapa: 'juntando' }, 1000);
    expect(frase(wrapper)).toBe(fala);

    await passo(wrapper, { fala: 'Achei 14. Vejo os motivos.' }, 1000);
    expect(frase(wrapper)).toBe('Achei 14. Vejo os motivos.');
  });

  // Num trabalho de vários minutos, a mesma frase parada pareceria travada.
  it('passado um tempo sem fala nova, a tela volta a seguir os passos', async () => {
    const fala = 'Vou arrumar a sua conta.';
    const wrapper = montar({ fala, etapa: 'ler_da_conta', sobre: 'inboxes' });

    await passo(wrapper, { fala, etapa: 'executar_acao' }, 14000);
    expect(frase(wrapper)).toBe(fala);

    await vi.advanceTimersByTimeAsync(1000);
    expect(frase(wrapper)).toBe('AUTONOMIA_GUIDE.STEP.CHANGE');

    await passo(wrapper, { fala: 'Falta uma caixa.', etapa: 'juntando' }, 1000);
    expect(frase(wrapper)).toBe('Falta uma caixa.');
  });

  it('mostra o que já ficou pronto, e quantos mais', async () => {
    const wrapper = montar({ etapa: 'executar_acao' });
    expect(wrapper.find('[data-feitos]').exists()).toBe(false);

    await passo(
      wrapper,
      {
        etapa: 'executar_acao',
        feitos: {
          total: 5,
          ultimos: ['Criei a C.', 'Criei a B.', 'Criei a A.'],
        },
      },
      0
    );
    expect(wrapper.findAll('[data-feitos] li').map(li => li.text())).toEqual([
      'Criei a C.',
      'Criei a B.',
      'Criei a A.',
    ]);
    expect(wrapper.find('[data-feitos]').text()).toContain('READY_MORE');
    expect(wrapper.find('[data-feitos]').text()).toContain('READY_CAN_CLOSE');
    expect(wrapper.emitted('cresceu')).toBeTruthy();
  });

  it('cada frase fica 1 segundo, e a última é a que vale', async () => {
    const wrapper = montar({ etapa: 'ler_anexo' });

    await passo(wrapper, { etapa: 'ler_pagina' }, 100);
    await passo(wrapper, { etapa: 'juntando' }, 100);
    expect(frase(wrapper)).toBe('AUTONOMIA_GUIDE.STEP.READ_ATTACHMENT');

    await vi.advanceTimersByTimeAsync(800);
    expect(frase(wrapper)).toBe('AUTONOMIA_GUIDE.STEP.PUT_TOGETHER');
  });

  // A frase nova pode ocupar mais linhas: sem o aviso, ela ficava atrás do campo.
  it('a frase trocou: avisa a conversa, que rola até ela', async () => {
    const wrapper = montar(null);
    await passo(wrapper, { fala: 'Vou olhar as vendas perdidas.' }, 1000);
    expect(wrapper.emitted('cresceu')).toHaveLength(1);
  });

  it('o texto surge correndo no lugar da etapa, e avisa que cresceu', async () => {
    const wrapper = montar({ etapa: 'juntando' });

    const texto = 'Você tem 12 conversas abertas hoje, e 3 delas esperam você.';
    await passo(wrapper, { texto }, 0);
    expect(wrapper.find('[data-etapa]').exists()).toBe(false);
    const comeco = wrapper.find('[data-trecho]').text();
    expect(comeco.length).toBeGreaterThan(0);
    expect(comeco.length).toBeLessThan(texto.length);
    expect(texto.split(' ')).toContain(
      comeco.split('\u2060')[0].split(' ').pop()
    );

    await vi.advanceTimersByTimeAsync(1000);
    expect(wrapper.find('[data-trecho]').text()).toBe(`${texto}\u2060●`);
    expect(wrapper.find('[data-etapa-falada]').text()).toBe('');
    expect(wrapper.emitted('cresceu').length).toBeGreaterThan(1);
  });

  it.each([
    ['parágrafo', 'Oi, Ana', 'P'],
    ['lista', 'Passos:\n\n- um\n- dois', 'LI'],
    ['lista com linha em branco', '1. Abra\n\n2. Toque aqui', 'P'],
    ['lista dentro de lista', '- um\n  - dois', 'LI'],
  ])('a bolinha fica colada na última letra: %s', async (_, texto, dono) => {
    const wrapper = montar({ texto });
    await vi.advanceTimersByTimeAsync(1000);

    const bolinha = wrapper.find('[data-trecho] span');
    expect(bolinha.text()).toBe('●');
    expect(bolinha.attributes('aria-hidden')).toBe('true');
    expect(bolinha.element.parentElement.tagName).toBe(dono);
    expect(bolinha.element.previousSibling.textContent.trim()).not.toBe('');
    expect(wrapper.findAll('[data-trecho] span')).toHaveLength(1);
    // Sem largura: a palavra não muda de linha por causa dela.
    expect(bolinha.classes()).toEqual(
      expect.arrayContaining(['inline-block', 'w-0'])
    );
  });

  it('a bolinha não desfaz o negrito que termina em ponto', async () => {
    const wrapper = montar({ texto: 'Comece pela Rita. **É a mais antiga.**' });
    await vi.advanceTimersByTimeAsync(1000);

    expect(wrapper.find('[data-trecho] strong').text()).toBe(
      'É a mais antiga.'
    );
  });

  it('a etapa entra na área falada depois de ela existir', async () => {
    const wrapper = montar({ etapa: 'juntando' });
    expect(wrapper.find('[data-etapa-falada]').text()).toBe('');

    await vi.advanceTimersByTimeAsync(100);
    expect(wrapper.find('[data-etapa-falada]').text()).toBe(
      'AUTONOMIA_GUIDE.STEP.PUT_TOGETHER'
    );
  });
});
