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
      'Não deu para salvar. A pergunta voltou a ficar como estava. Toque nela de novo. Se não der, fale com o suporte da Autonom.ia.'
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

  // #3574: os nomes guardados não passam mais na conferência. Tocar de novo não resolve: a gaveta fecha e a página
  // abre a parte que conserta, com o campo marcado.
  it('takes the person to the part that fixes the stored names', async () => {
    api.salvarDados.mockRejectedValue({
      response: {
        status: 422,
        data: { code: 'nome_corretora', campo: 'nome_corretora' },
      },
    });
    const wrapper = montar();
    await abrir(wrapper);
    no('[data-pergunta="motivo"][role="switch"]').click();
    await flushPromises();

    const [[recusa]] = wrapper.emitted('consertar');
    expect(recusa.campo).toBe('nome_corretora');
    expect(alerta).toHaveBeenCalledWith(
      'Para guardar as perguntas, corrija antes o nome de Bia ou os dados da corretora. Abrimos essa parte para você: o campo marcado é o que precisa mudar.'
    );
    expect(no('[data-pergunta="motivo"]')).toBeNull();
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
});
