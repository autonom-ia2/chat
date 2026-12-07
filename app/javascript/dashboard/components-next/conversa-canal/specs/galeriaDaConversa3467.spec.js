import { computed, nextTick } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import ptBR from 'dashboard/i18n/locale/pt_BR/conversaCanal.json';
import { useAlert } from 'dashboard/composables';
import GaleriaDaConversa from '../galeria/GaleriaDaConversa.vue';

// #3467 — a galeria antiga (GalleryView do Chatwoot) não cabia a 390 px: o Fechar ficava fora da tela, a data saía em
// inglês e no fuso do navegador, e o Baixar usava fetch, que falha em produção (bucket sem CORS).
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useStoreGetters: () => ({ getCurrentUser: computed(() => ({ id: 1 })) }),
  useMapGetter: () => computed(() => false),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    currentAccount: computed(() => ({ timezone: 'America/Sao_Paulo' })),
  }),
}));
vi.mock('vue-router', () => ({ useRouter: () => ({ listening: true }) }));

const STORAGE = `${window.location.origin}/rails/active_storage/blobs/redirect/abc--1`;
const contato = { id: 9, name: 'Carlos Pereira' };
// 7/12/2026 14:59 UTC = 11:59 em São Paulo
const QUANDO = Date.UTC(2026, 11, 7, 14, 59) / 1000;
const foto = (id, extra = {}) => ({
  id,
  message_id: 500,
  file_type: 'image',
  data_url: `${STORAGE}/IMG-${id}.jpg`,
  created_at: QUANDO,
  sender: contato,
  ...extra,
});
const FOTOS = [foto(1), foto(2), foto(3)];

let telaGrande = true;
const links = [];
const montadas = [];

const montar = ({ anexo = FOTOS[1], todos = FOTOS } = {}) => {
  const wrapper = mount(GaleriaDaConversa, {
    props: { attachment: anexo, allAttachments: todos, show: true },
    attachTo: document.body,
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: ptBR },
          missingWarn: false,
          fallbackWarn: false,
        }),
      ],
      stubs: { teleport: true },
      directives: { tooltip: {} },
    },
  });
  montadas.push(wrapper);
  return wrapper;
};

// O voltar do histórico (que tira o passo da galeria) chega numa tarefa, não numa promessa.
const esperarVoltar = async () => {
  await flushPromises();
  await new Promise(resolve => {
    setTimeout(resolve, 20);
  });
  await flushPromises();
};

const botao = (wrapper, nome) => wrapper.find(`[aria-label="${nome}"]`);
const tecla = key =>
  document.dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true }));

beforeEach(() => {
  window.history.replaceState(null, '');
  telaGrande = true;
  links.length = 0;
  window.matchMedia = vi.fn(() => ({ matches: telaGrande }));
  vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(
    function guardar() {
      links.push({ href: this.href, download: this.download });
    }
  );
  vi.spyOn(navigator, 'onLine', 'get').mockReturnValue(true);
  useAlert.mockClear();
});

afterEach(() => {
  montadas.splice(0).forEach(wrapper => wrapper.unmount());
  vi.restoreAllMocks();
  document.body.innerHTML = '';
});

describe('GaleriaDaConversa (#3467)', () => {
  it('mostra data e hora no idioma e no fuso da conta, e "Você" para quem mandou sendo eu', async () => {
    const wrapper = montar();
    await nextTick();
    expect(wrapper.text()).toContain('Carlos Pereira');
    expect(wrapper.text()).toContain('7 de dez. de 2026, 11:59');

    const minha = foto(2, { sender: { id: 1, name: 'Marina' } });
    const outra = montar({ anexo: minha, todos: [minha] });
    await nextTick();
    expect(outra.text()).toContain('Você');
  });

  it('abre no anexo tocado, mesmo com vários anexos na mesma mensagem', async () => {
    const wrapper = montar({ anexo: FOTOS[2] });
    await nextTick();
    expect(wrapper.find('img').attributes('src')).toBe(FOTOS[2].data_url);
    expect(wrapper.find('footer').text()).toBe('3 de 3');
  });

  it('esconde a seta que não leva a lugar nenhum', async () => {
    const primeira = montar({ anexo: FOTOS[0] });
    await nextTick();
    expect(botao(primeira, 'Anterior').exists()).toBe(false);
    expect(botao(primeira, 'Próxima').exists()).toBe(true);

    await botao(primeira, 'Próxima').trigger('click');
    expect(primeira.find('footer').text()).toBe('2 de 3');
    expect(botao(primeira, 'Anterior').exists()).toBe(true);
  });

  it('sem rodapé quando há uma foto só', async () => {
    const wrapper = montar({ anexo: FOTOS[0], todos: [FOTOS[0]] });
    await nextTick();
    expect(wrapper.find('footer').exists()).toBe(false);
  });

  it('baixa por link direto do Active Storage, sem fetch, e avisa onde vai o arquivo', async () => {
    const busca = vi.spyOn(window, 'fetch');
    const wrapper = montar();
    await nextTick();
    await botao(wrapper, 'Baixar').trigger('click');

    expect(busca).not.toHaveBeenCalled();
    expect(links).toHaveLength(1);
    expect(new URL(links[0].href).searchParams.get('disposition')).toBe(
      'attachment'
    );
    expect(links[0].download).toBe('IMG-2.jpg');
    expect(useAlert).toHaveBeenCalledWith(
      'Baixando. O arquivo vai para a pasta Downloads.'
    );
  });

  it('sem internet não tenta baixar e diz o que fazer', async () => {
    vi.spyOn(navigator, 'onLine', 'get').mockReturnValue(false);
    const wrapper = montar();
    await nextTick();
    await botao(wrapper, 'Baixar').trigger('click');

    expect(links).toHaveLength(0);
    expect(useAlert).toHaveBeenCalledWith(
      'Sem internet agora. Confira o Wi-Fi ou os dados do celular e toque em Baixar de novo.'
    );
  });

  it('foto que não abre mostra o porquê e "Tentar de novo" recarrega', async () => {
    const wrapper = montar();
    await nextTick();
    await wrapper.find('img').trigger('error');

    const aviso = wrapper.find('[role="alert"]');
    expect(aviso.text()).toContain('Não conseguimos abrir esta foto.');
    expect(wrapper.find('img').exists()).toBe(false);

    await aviso.find('button').trigger('click');
    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    expect(wrapper.find('img').exists()).toBe(true);
    expect(wrapper.find('[role="status"]').exists()).toBe(true);
  });

  it('no celular o menu "Mais" tem o nome de cada ação, e o Esc fecha primeiro o menu', async () => {
    const wrapper = montar();
    await flushPromises();
    await botao(wrapper, 'Mais opções').trigger('click');

    const itens = wrapper.findAll('[role="menuitem"]').map(item => item.text());
    expect(itens).toEqual([
      'Baixar',
      'Aproximar',
      'Afastar',
      'Girar para a esquerda',
      'Girar para a direita',
    ]);

    tecla('Escape');
    await nextTick();
    expect(wrapper.find('[role="menu"]').exists()).toBe(false);
    expect(wrapper.emitted('close')).toBeUndefined();

    tecla('Escape');
    await esperarVoltar();
    expect(wrapper.emitted('close')).toHaveLength(1);
  });

  it('"Aproximar" do menu deixa o menu aberto; girar fecha', async () => {
    const wrapper = montar();
    await nextTick();
    await botao(wrapper, 'Mais opções').trigger('click');
    const item = nome =>
      wrapper
        .findAll('[role="menuitem"]')
        .find(elemento => elemento.text() === nome);

    await item('Aproximar').trigger('click');
    expect(wrapper.find('[role="menu"]').exists()).toBe(true);

    await item('Girar para a direita').trigger('click');
    expect(wrapper.find('[role="menu"]').exists()).toBe(false);
  });

  it('tocar fora da foto não fecha no celular; no computador fecha', async () => {
    telaGrande = false;
    const celular = montar();
    await nextTick();
    await celular.find('[role="dialog"]').trigger('click');
    await flushPromises();
    expect(celular.emitted('close')).toBeUndefined();

    telaGrande = true;
    await celular.find('[role="dialog"]').trigger('click');
    await esperarVoltar();
    expect(celular.emitted('close')).toHaveLength(1);
  });

  it('o rodapé não fecha a galeria', async () => {
    const wrapper = montar();
    await nextTick();
    await wrapper.find('footer').trigger('click');
    await flushPromises();
    expect(wrapper.emitted('close')).toBeUndefined();
  });

  it('o voltar do Android fecha a galeria', async () => {
    const wrapper = montar();
    await nextTick();
    expect(window.history.state?.galeriaDaConversa).toBe(true);
    window.history.back();
    await esperarVoltar();
    expect(wrapper.emitted('close')).toHaveLength(1);
  });

  it('o Fechar fecha e devolve show = false', async () => {
    const wrapper = montar();
    await nextTick();
    await botao(wrapper, 'Fechar').trigger('click');
    await esperarVoltar();
    expect(wrapper.emitted('close')).toHaveLength(1);
    expect(wrapper.emitted('update:show')).toEqual([[false]]);
  });

  it('fechar duas vezes seguidas avisa uma vez só', async () => {
    const wrapper = montar();
    await nextTick();
    await botao(wrapper, 'Fechar').trigger('click');
    tecla('Escape');
    await esperarVoltar();
    expect(wrapper.emitted('close')).toHaveLength(1);
  });
});
