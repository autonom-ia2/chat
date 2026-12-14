import { mount, flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import PerguntasDoContratado from '../../components/pagina/PerguntasDoContratado.vue';

// #3505 — "O que {nome} pergunta" na página do contratado: a lista do catálogo dele (as obrigatórias com cadeado, sem
// "Suas perguntas"); cada toque grava só os ids ligados (o servidor mantém os nomes). Cópia real (pt_BR).
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  // A gaveta abre num TeleportWithDirection, que lê a direção do texto na store.
  return { useMapGetter: () => computed(() => false) };
});
const alerta = vi.hoisted(() => vi.fn());
vi.mock('dashboard/composables', () => ({ useAlert: alerta }));
const api = vi.hoisted(() => ({ salvarDados: vi.fn() }));
vi.mock('dashboard/api/autonomia/contratados', () => ({ default: api }));

withFullI18n('pt_BR');

const PERGUNTAS = [
  {
    id: 'destinos',
    texto: 'Para onde vai a viagem?',
    bloco: 'A viagem',
    fixa: true,
    tirada: false,
  },
  {
    id: 'datas',
    texto: 'Quais as datas de ida e de volta?',
    bloco: 'A viagem',
    fixa: true,
    tirada: false,
  },
  {
    id: 'motivo',
    texto: 'É viagem a passeio, estudo, trabalho ou cruzeiro?',
    bloco: 'A viagem',
    fixa: false,
    tirada: true,
  },
  {
    id: 'idades',
    texto: 'Qual a idade de cada viajante?',
    bloco: 'Quem viaja',
    fixa: true,
    tirada: false,
  },
  {
    id: 'anuais',
    texto: 'Viaja várias vezes no ano?',
    bloco: 'Quem viaja',
    fixa: false,
    tirada: false,
  },
];
const agente = (perguntas = PERGUNTAS) => ({
  id: 9,
  name: 'Bia',
  contratado: {
    modelo: 'seguro_viagem_universal',
    nome_agente: 'Bia',
    nome_corretora: 'Corretora Exemplo',
    sobre_corretora: null,
    perguntas,
  },
});

const montadas = [];
const montar = (props = {}) => {
  const wrapper = mount(PerguntasDoContratado, {
    props: { agente: agente(), nome: 'Bia', podeMudar: true, ...props },
    attachTo: document.body,
  });
  montadas.push(wrapper);
  return wrapper;
};
const no = seletor => document.querySelector(seletor);
const abrir = async wrapper => {
  await wrapper.get('[data-abrir-perguntas]').trigger('click');
  await flushPromises();
};

describe('PerguntasDoContratado (#3505)', () => {
  beforeEach(() => {
    api.salvarDados.mockReset();
    api.salvarDados.mockResolvedValue({ data: {} });
    alerta.mockReset();
  });

  afterEach(() => {
    montadas.splice(0).forEach(wrapper => wrapper.unmount());
    document.body.innerHTML = '';
  });

  it('counts the questions that are on, the required ones included', () => {
    const wrapper = montar();
    expect(wrapper.text()).toContain('O que Bia pergunta');
    expect(wrapper.get('[data-quantas]').text()).toBe(
      '4 perguntas antes de cotar'
    );
    expect(wrapper.get('[data-abrir-perguntas]').text()).toBe('Alterar');
  });

  it('opens the catalog: the required ones locked and no "Suas perguntas"', async () => {
    const wrapper = montar();
    await abrir(wrapper);
    const gaveta = no('[role="dialog"]');
    expect(gaveta.textContent).toContain('Desligada: Bia não pergunta.');
    expect(
      gaveta.querySelector('[data-pergunta="destinos"][data-fixa]')
    ).not.toBeNull();
    expect(
      gaveta.querySelector('[data-pergunta="motivo"][role="switch"]')
    ).not.toBeNull();
    expect(gaveta.textContent).not.toContain('Suas perguntas');
  });

  it('saves only the questions that are on, without the names', async () => {
    const wrapper = montar();
    await abrir(wrapper);
    no('[data-pergunta="motivo"][role="switch"]').click();
    await flushPromises();

    expect(api.salvarDados).toHaveBeenCalledWith(9, {
      perguntas: ['motivo', 'anuais'],
    });
    expect(wrapper.emitted('atualizado')).toHaveLength(1);
    expect(wrapper.get('[data-quantas]').text()).toBe(
      '5 perguntas antes de cotar'
    );
  });

  it('turning every optional one off sends an empty list', async () => {
    const wrapper = montar();
    await abrir(wrapper);
    // Só o primeiro bloco vem aberto: abre "Quem viaja" para chegar à pergunta.
    no('[data-bloco="Quem viaja"] h3 button').click();
    await flushPromises();
    no('[data-pergunta="anuais"][role="switch"]').click();
    await flushPromises();
    expect(api.salvarDados.mock.calls.at(-1)[1].perguntas).toEqual([]);
  });

  it('keeps the list and says what to do when the server refuses', async () => {
    api.salvarDados.mockRejectedValue({ response: { status: 500 } });
    const wrapper = montar();
    await abrir(wrapper);
    no('[data-pergunta="motivo"][role="switch"]').click();
    await flushPromises();

    expect(alerta).toHaveBeenCalledWith(
      'Não deu para salvar. O que você tocou voltou a ficar como estava. Toque de novo. Se não der, fale com o suporte da Autonom.ia.'
    );
    expect(wrapper.emitted('atualizado')).toBeUndefined();
    expect(
      no('[data-pergunta="motivo"][role="switch"]').getAttribute('aria-checked')
    ).toBe('false');
    expect(wrapper.get('[data-quantas]').text()).toBe(
      '4 perguntas antes de cotar'
    );
  });

  it('says to tap Change again when the save fails after the drawer closed', async () => {
    let recusar;
    api.salvarDados.mockReturnValue(
      new Promise((_, rejeitar) => {
        recusar = rejeitar;
      })
    );
    const wrapper = montar();
    await abrir(wrapper);
    no('[data-pergunta="motivo"][role="switch"]').click();
    await flushPromises();
    no('[data-fechar]').click();
    await flushPromises();
    expect(no('[role="dialog"]')).toBeNull();

    recusar({ response: { status: 500 } });
    await flushPromises();

    expect(alerta).toHaveBeenCalledWith(
      'Não deu para salvar a mudança nas perguntas de Bia. Ficou como estava. Toque em Alterar e mude de novo. Se não der, fale com o suporte da Autonom.ia.'
    );
  });

  it('re-reads the agent when the server says the question list changed', async () => {
    api.salvarDados.mockRejectedValue({
      response: {
        status: 422,
        data: { code: 'perguntas', campo: 'perguntas' },
      },
    });
    const wrapper = montar();
    await abrir(wrapper);
    no('[data-pergunta="motivo"][role="switch"]').click();
    await flushPromises();

    expect(wrapper.emitted('atualizado')).toHaveLength(1);
    expect(alerta).toHaveBeenCalledWith(
      'A lista de perguntas mudou. A lista nova já está na tela: toque na pergunta de novo.'
    );
  });

  it('only shows the list to whoever only views: no switch, each row says if it is asked', async () => {
    const wrapper = montar({ podeMudar: false });
    expect(wrapper.get('[data-abrir-perguntas]').text()).toBe('Ver');
    await abrir(wrapper);
    const gaveta = no('[role="dialog"]');
    expect(gaveta.textContent).toContain(
      'Para mudar esta lista, fale com quem cuida dos agentes na sua conta.'
    );
    expect(gaveta.querySelector('[role="switch"]')).toBeNull();
    expect(
      gaveta.querySelector('[data-pergunta="motivo"][data-so-ler]').textContent
    ).toContain('Não pergunta');
    expect(
      gaveta.querySelector('[data-pergunta="destinos"][data-fixa]')
    ).not.toBeNull();
  });

  // #3569 — o bloco "Depois do preço" (Justos): conta à parte, explica como oferece e grava junto das perguntas.
  describe('with the "Depois do preço" block', () => {
    const COM_OFERTAS = [
      {
        id: 'placa',
        texto: 'Qual a placa do carro?',
        bloco: 'O carro',
        fixa: true,
        tirada: false,
      },
      {
        id: 'leilao',
        texto: 'O carro veio de leilão ou já teve perda total?',
        bloco: 'O carro',
        fixa: false,
        tirada: true,
      },
      {
        id: 'carro_reserva_maior',
        texto: 'Quer carro reserva por mais dias?',
        bloco: 'Melhorias depois do preço',
        fixa: false,
        tirada: true,
        depois: true,
      },
      {
        id: 'vidros',
        texto: 'Quer incluir a assistência de vidros?',
        bloco: 'Melhorias depois do preço',
        fixa: false,
        tirada: true,
        depois: true,
      },
    ];

    it('counts the questions before quoting apart from the offers after the price', () => {
      const wrapper = montar({ agente: agente(COM_OFERTAS), nome: 'Juliete' });
      expect(wrapper.get('[data-quantas]').text()).toBe(
        '1 pergunta antes de cotar'
      );
      expect(wrapper.get('[data-ofertas]').text()).toBe(
        'Nenhuma melhoria oferecida depois do preço'
      );
      expect(wrapper.text()).toContain('O que Juliete pergunta e oferece');
      expect(wrapper.text()).toContain(
        'Depois do preço, Juliete oferece as melhorias que você escolher.'
      );
    });

    it('turns an offer on and saves it with the questions', async () => {
      const wrapper = montar({ agente: agente(COM_OFERTAS), nome: 'Juliete' });
      await abrir(wrapper);
      no('[data-bloco="Melhorias depois do preço"] h3 button').click();
      await flushPromises();
      const gaveta = no('[role="dialog"]');
      expect(gaveta.textContent).toContain(
        'Depois de mostrar o preço, Juliete cita até 3 destas melhorias'
      );
      expect(gaveta.querySelector('[data-ligadas]').textContent.trim()).toBe(
        '1'
      );
      expect(
        gaveta.querySelector('[data-melhorias-ligadas]').textContent.trim()
      ).toBe('Nenhuma melhoria oferecida depois do preço');
      const blocoMelhorias = no('[data-bloco="Melhorias depois do preço"]');
      expect(
        blocoMelhorias
          .querySelector('[data-ligar-todas]')
          .getAttribute('aria-label')
      ).toBe('Ligar todas as melhorias de Melhorias depois do preço');
      no('[data-pergunta="vidros"][role="switch"]').click();
      await flushPromises();

      expect(api.salvarDados).toHaveBeenCalledWith(9, {
        perguntas: ['vidros'],
      });
      expect(wrapper.get('[data-quantas]').text()).toBe(
        '1 pergunta antes de cotar'
      );
      expect(wrapper.get('[data-ofertas]').text()).toBe(
        '1 melhoria oferecida depois do preço'
      );
      expect(no('[data-melhorias-ligadas]').textContent.trim()).toBe(
        'Mais 1 melhoria oferecida depois do preço'
      );
    });

    it('whoever only views reads "Oferece" or "Não oferece" on the upgrades', async () => {
      const wrapper = montar({
        agente: agente(COM_OFERTAS),
        nome: 'Juliete',
        podeMudar: false,
      });
      await abrir(wrapper);
      no('[data-bloco="Melhorias depois do preço"] h3 button').click();
      await flushPromises();
      expect(no('[data-pergunta="vidros"][data-so-ler]').textContent).toContain(
        'Não oferece'
      );
    });
  });

  it('a model without offers keeps the old texts and no offers line', () => {
    const wrapper = montar();
    expect(wrapper.find('[data-ofertas]').exists()).toBe(false);
    expect(wrapper.text()).not.toContain('Depois do preço');
    expect(wrapper.text()).toContain('O que Bia pergunta');
  });
});
