import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import FaixaDaVenda from '../components/FaixaDaVenda.vue';
import VendasNoDirectAPI from 'dashboard/api/vendasNoDirect';

// #4010: quem precisa de você, no alto de Seus posts. Dados sintéticos.
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/vendasNoDirect', () => ({
  default: { get: vi.fn(), marcarChamada: vi.fn(), porDeVolta: vi.fn() },
}));
const push = vi.hoisted(() => vi.fn());
const pode = vi.hoisted(() => ({ __v_isRef: true, value: false }));
vi.mock('dashboard/composables/useCanManage', () => ({
  usePermissionGranted: () => pode,
}));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: 1 }, query: {} }),
  useRouter: () => ({ push }),
}));
withFullI18n('pt_BR');

const pessoa = (id, extra = {}) => ({
  id,
  sale_id: id * 10,
  kind: 'wants',
  name: `Pessoa ${id}`,
  said: 'quero sim!',
  at: new Date(Date.now() - 2 * 60 * 1000).toISOString(),
  phone: null,
  best_time: null,
  direct_open: true,
  conversation_path: `/app/accounts/1/conversations/${id}`,
  comment: {
    network: 'instagram',
    comment_id: 'c1',
    post_id: 'p1',
    perfil: 'instagram-9',
  },
  ...extra,
});
const PAROU = {
  inbox_id: 7,
  entry: { action: 'poe', name: 'Ana' },
  can_bring_back: true,
};

let faixa;
const montar = async (dados, props = {}) => {
  VendasNoDirectAPI.get.mockResolvedValue({
    data: { waiting: [], stopped: [], ...dados },
  });
  faixa = mount(FaixaDaVenda, { props });
  await flushPromises();
  return faixa;
};
const texto = seletor => faixa.find(seletor).text();
const botao = () => faixa.find('[data-faixa-botao]');
const linhas = () =>
  faixa
    .findAll('[data-faixa-linha]')
    .map(linha => linha.attributes('data-faixa-linha'));

describe('FaixaDaVenda', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    window.open = vi.fn();
    pode.value = false;
  });
  afterEach(() => faixa.unmount());

  it('ninguém esperando: não aparece nada', async () => {
    await montar();
    expect(faixa.find('[data-faixa-da-venda]').exists()).toBe(false);
  });

  it('a leitura falhou: não aparece nada, e a volta à tela lê de novo', async () => {
    await montar();
    VendasNoDirectAPI.get.mockResolvedValue({
      data: { waiting: [pessoa(1)], stopped: [] },
    });
    document.dispatchEvent(new Event('visibilitychange'));
    await flushPromises();
    expect(texto('h2')).toBe('Pessoa 1 quer comprar');
  });

  it('com o Direct aberto, Responder abre a conversa', async () => {
    await montar({ waiting: [pessoa(1)] });
    expect(texto('[data-faixa-primeira]')).toContain('“quero sim!”');
    await botao().trigger('click');
    expect(push).toHaveBeenCalledWith('/app/accounts/1/conversations/1');
  });

  it('com o Direct fechado, Responder abre o post de onde a pessoa veio, no perfil dele', async () => {
    await montar({ waiting: [pessoa(1, { direct_open: false })] });
    await botao().trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'seus_posts_cuidar',
      params: { accountId: 1, postId: 'p1' },
      query: { perfil: 'instagram-9' },
    });
  });

  it('com o Direct fechado e a pessoa vinda de um anúncio, abre o anúncio', async () => {
    const comment = { network: 'instagram', comment_id: 'c', ad_id: 'a1' };
    await montar({ waiting: [pessoa(1, { direct_open: false, comment })] });
    await botao().trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'campaigns_meta_ads_cuidar',
      params: { accountId: 1, adId: 'a1' },
    });
  });

  it('com o número, chama no WhatsApp, a pessoa sai, e "Ainda não falei" a traz de volta', async () => {
    const mari = pessoa(1, {
      name: 'Mari',
      phone: '+5511988881234',
      best_time: 'à noite',
    });
    VendasNoDirectAPI.marcarChamada.mockImplementation((_id, chamou) =>
      Promise.resolve({ data: { waiting: chamou ? [] : [mari], stopped: [] } })
    );
    await montar({ waiting: [mari] });
    expect(texto('[data-faixa-primeira]')).toContain('Prefere à noite');
    expect(texto('[data-faixa-primeira]')).toContain('(11) 98888-1234');

    await botao().trigger('click');
    await flushPromises();
    expect(window.open).toHaveBeenCalledWith(
      'https://wa.me/5511988881234',
      '_blank',
      'noopener'
    );
    expect(VendasNoDirectAPI.marcarChamada).toHaveBeenCalledWith(10, true);
    expect(faixa.find('[data-faixa-da-venda]').exists()).toBe(false);
    expect(texto('[data-faixa-recado]')).toContain(
      'Abrimos o WhatsApp de Mari.'
    );

    await faixa.find('[data-faixa-recado-acao]').trigger('click');
    await flushPromises();
    expect(VendasNoDirectAPI.marcarChamada).toHaveBeenLastCalledWith(10, false);
    expect(texto('h2')).toBe('Mari quer comprar');
    expect(texto('[data-faixa-recado]')).toBe(
      'Certo. Mari continua esperando você.'
    );
  });

  it('o Direct parado vem primeiro; um toque põe a atendente de volta', async () => {
    VendasNoDirectAPI.porDeVolta.mockResolvedValue({ data: {} });
    await montar({ stopped: [PAROU], waiting: [pessoa(1)] });
    expect(texto('h2')).toBe('Seu Direct está sem resposta');
    expect(botao().text()).toBe('Colocar Ana de volta');
    expect(linhas()).toEqual(['1']);

    VendasNoDirectAPI.get.mockResolvedValue({
      data: { waiting: [pessoa(1)], stopped: [] },
    });
    await botao().trigger('click');
    await flushPromises();
    expect(VendasNoDirectAPI.porDeVolta).toHaveBeenCalledWith(7, PAROU.entry);
    expect(texto('[data-faixa-recado]')).toBe(
      'Pronto. Ana já está respondendo no seu Direct.'
    );
    expect(texto('h2')).toBe('Pessoa 1 quer comprar');
  });

  it('não deu para pôr de volta: diz e deixa tocar de novo', async () => {
    VendasNoDirectAPI.porDeVolta.mockRejectedValue(new Error('500'));
    await montar({ stopped: [PAROU] });
    await botao().trigger('click');
    await flushPromises();
    expect(texto('[data-faixa-recado]')).toBe('Não deu agora. Toque de novo.');
    expect(botao().attributes('aria-busy')).toBeUndefined();
  });

  it('quem não pode pôr de volta copia o link', async () => {
    await montar({ stopped: [{ ...PAROU, can_bring_back: false }] });
    expect(botao().text()).toBe('Copiar o link');
  });

  it('ninguém entra com um toque: quem cuida dos agentes vai para Agentes', async () => {
    pode.value = true;
    await montar({
      stopped: [{ ...PAROU, entry: null, can_bring_back: false }],
    });
    expect(botao().text()).toBe('Abrir Agentes');
    await botao().trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_agents_index',
      params: { accountId: 1 },
    });
  });

  it('três pessoas aparecem todas; com mais, "Ver mais" abre ali mesmo', async () => {
    await montar({ waiting: [1, 2, 3].map(id => pessoa(id)) });
    expect(linhas()).toEqual(['2', '3']);
    expect(faixa.find('[data-faixa-ver-mais]').exists()).toBe(false);
    faixa.unmount();

    await montar({ waiting: [1, 2, 3, 4, 5].map(id => pessoa(id)) });
    expect(linhas()).toEqual(['2']);
    expect(texto('[data-faixa-ver-mais]')).toBe('Ver mais 3 pessoas');
    await faixa.find('[data-faixa-ver-mais]').trigger('click');
    expect(linhas()).toEqual(['2', '3', '4', '5']);
    expect(texto('[data-faixa-ver-mais]')).toBe('Ver menos');
  });

  it('os comentários entram embaixo; sozinhos, viram o destaque', async () => {
    await montar({ waiting: [pessoa(1)] }, { noComentario: 2 });
    expect(texto('[data-faixa-linha="comentarios"]')).toContain(
      '2 comentários esperam resposta'
    );
    await faixa.find('[data-faixa-linha="comentarios"]').trigger('click');
    expect(faixa.emitted('verComentarios')).toHaveLength(1);
    faixa.unmount();

    await montar({}, { noComentario: 50, ouMais: true });
    expect(texto('h2')).toBe('50 ou mais comentários esperam resposta');
    expect(botao().text()).toBe('Ver comentários');
  });

  it('o post que não começou a vender fica embaixo de quem espera; sozinho, vira o destaque', async () => {
    const POST = {
      kind: 'post',
      target_id: '1790',
      perfil: 'instagram-7',
      error: 'try_again',
      sells_text: 'Mentoria de vendas...',
    };
    await montar(
      { waiting: [pessoa(1)], not_started: [POST] },
      { noComentario: 2 }
    );
    expect(texto('h2')).toBe('Pessoa 1 quer comprar');
    expect(linhas()).toEqual(['nao-comecou-1790', 'comentarios']);
    expect(
      faixa.find('[data-faixa-linha="nao-comecou-1790"]').text()
    ).toContain('Não começou a vender: Mentoria de vendas...');
    await faixa.find('[data-faixa-linha="nao-comecou-1790"]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'seus_posts_cuidar',
      params: { accountId: 1, postId: '1790' },
      query: { perfil: 'instagram-7', venda: 1 },
    });
    faixa.unmount();

    await montar({
      not_started: [{ kind: 'ad', target_id: '7', error: 'try_again' }],
    });
    expect(texto('h2')).toBe('Um anúncio não começou a vender');
    expect(faixa.text()).toContain('O que você escreveu está guardado.');
    expect(botao().text()).toBe('Continuar');
    await botao().trigger('click');
    expect(push).toHaveBeenLastCalledWith({
      name: 'campaigns_meta_ads_cuidar',
      params: { accountId: 1, adId: '7' },
      query: { venda: 1 },
    });
  });

  it('quem já vende: o que não valeu foi a mudança', async () => {
    const POST = {
      kind: 'post',
      target_id: '1790',
      perfil: 'instagram-7',
      error: 'try_again',
      sells_text: 'Curso novo',
      selling: true,
    };
    await montar({ waiting: [pessoa(1)], not_started: [POST] });
    expect(
      faixa.find('[data-faixa-linha="nao-comecou-1790"]').text()
    ).toContain('Mudança não guardada: Curso novo');
    faixa.unmount();

    await montar({ not_started: [POST] });
    expect(texto('h2')).toBe('Uma mudança não foi guardada');
    expect(faixa.text()).toContain('“Curso novo” ainda não vale.');
  });

  it('a leitura que ficou para trás não devolve quem ela acabou de chamar', async () => {
    const mari = pessoa(1, { name: 'Mari', phone: '+5511988881234' });
    await montar({ waiting: [mari] });
    let atrasada;
    VendasNoDirectAPI.get.mockReturnValueOnce(
      new Promise(resolve => {
        atrasada = resolve;
      })
    );
    document.dispatchEvent(new Event('visibilitychange'));
    VendasNoDirectAPI.marcarChamada.mockResolvedValue({
      data: { waiting: [], stopped: [] },
    });
    await botao().trigger('click');
    await flushPromises();
    atrasada({ data: { waiting: [mari], stopped: [] } });
    await flushPromises();
    expect(faixa.find('[data-faixa-da-venda]').exists()).toBe(false);
  });

  it('voltou do WhatsApp antes de a marca ser gravada: quem ela chamou não reaparece', async () => {
    const mari = pessoa(1, { name: 'Mari', phone: '+5511988881234' });
    await montar({ waiting: [mari] });
    let gravou;
    VendasNoDirectAPI.marcarChamada.mockReturnValue(
      new Promise(resolve => {
        gravou = resolve;
      })
    );
    await botao().trigger('click');
    document.dispatchEvent(new Event('visibilitychange'));
    await flushPromises();
    expect(faixa.find('[data-faixa-da-venda]').exists()).toBe(false);

    gravou({ data: { waiting: [], stopped: [] } });
    await flushPromises();
    expect(faixa.find('[data-faixa-da-venda]').exists()).toBe(false);
  });

  it('sem nome, a pessoa é "Alguém"', async () => {
    await montar({ waiting: [pessoa(1, { name: null, kind: 'price' })] });
    expect(texto('h2')).toBe('Alguém perguntou o preço');
  });
});
