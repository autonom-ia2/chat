import { withFullI18n } from 'test-i18n';
import { mount, flushPromises } from '@vue/test-utils';
import LigacoesWahaAPI from 'dashboard/api/ligacoesWaha';
import MusicaDaCaixa from '../MusicaDaCaixa.vue';

withFullI18n();

vi.mock('dashboard/api/ligacoesWaha', () => ({
  default: { musica: vi.fn(), trocarMusica: vi.fn(), apagarMusica: vi.fn() },
}));

const PADRAO = '/audio/dashboard/musica-de-espera-padrao.mp3';
const BASE = { disponivel: true, pode_mudar: true };

// #3775: "Ouvir" aparece com a música padrão e com a própria, e toca a que o cliente escuta na espera.
describe('MusicaDaCaixa: ouvir a música de espera', () => {
  const tocou = [];
  // O Audio do navegador: guarda o que foi tocado.
  const AudioFalso = vi.fn(url => {
    tocou.push(url);
    return { play: () => Promise.resolve(), pause: vi.fn() };
  });

  beforeEach(() => {
    tocou.length = 0;
    vi.stubGlobal('Audio', AudioFalso);
  });

  afterEach(() => vi.unstubAllGlobals());

  const montar = async dados => {
    LigacoesWahaAPI.musica.mockResolvedValue({ data: { ...BASE, ...dados } });
    const wrapper = mount(MusicaDaCaixa, { props: { inbox: { id: 7 } } });
    await flushPromises();
    return wrapper;
  };
  // O botão do design system vem como stub, com o rótulo no atributo.
  const botaoOuvir = wrapper => wrapper.get('button[label="Listen"]');

  it('com a padrão, "Listen" toca a música padrão', async () => {
    const wrapper = await montar({ propria: false, ouvir_url: PADRAO });

    expect(wrapper.text()).toContain('Default music');
    await botaoOuvir(wrapper).trigger('click');

    expect(tocou).toEqual([PADRAO]);
    expect(wrapper.find('button[label="Stop"]').exists()).toBe(true);
  });

  it('com a própria, "Listen" toca a música enviada', async () => {
    const wrapper = await montar({
      propria: true,
      nome: 'jingle.mp3',
      duracao_segundos: 90,
      ouvir_url: '/rails/active_storage/blobs/jingle.mp3',
    });

    expect(wrapper.text()).toContain('jingle.mp3');
    await botaoOuvir(wrapper).trigger('click');

    expect(tocou).toEqual(['/rails/active_storage/blobs/jingle.mp3']);
  });

  it('voltar para a padrão continua com "Listen"', async () => {
    const wrapper = await montar({
      propria: true,
      nome: 'jingle.mp3',
      duracao_segundos: 90,
      ouvir_url: '/rails/active_storage/blobs/jingle.mp3',
    });
    LigacoesWahaAPI.apagarMusica.mockResolvedValue({
      data: { ...BASE, propria: false, ouvir_url: PADRAO },
    });

    wrapper
      .findComponent({ name: 'MusicaDeEspera' })
      .vm.$emit('voltarParaPadrao');
    await flushPromises();
    await botaoOuvir(wrapper).trigger('click');

    expect(tocou).toEqual([PADRAO]);
  });
});
