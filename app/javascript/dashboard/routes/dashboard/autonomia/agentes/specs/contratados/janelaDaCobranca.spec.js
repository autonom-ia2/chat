import { nextTick } from 'vue';
import { mount, flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import JanelaDaCobranca from '../../components/pagina/JanelaDaCobranca.vue';
import PlanoNaPagina from '../../components/pagina/PlanoNaPagina.vue';

// #3719 PR 2 — a confirmação da cobrança do agente contratado: o texto vem do servidor (a janela com a versão), um
// toque só vale, e cada falha tem saída (409 mostra a janela nova; recusa, a mensagem; rede, a nova tentativa sozinha).
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await import('vue');
  return { useMapGetter: () => computed(() => false) };
});
const api = vi.hoisted(() => ({
  plano: vi.fn(),
  aceitar: vi.fn(),
  parar: vi.fn(),
}));
vi.mock('dashboard/api/autonomia/contratados', () => ({ default: api }));
const admin = vi.hoisted(() => ({ valor: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => admin.valor) }) };
});

// Cópia real (pt_BR).
withFullI18n('pt_BR');

const janela = (extra = {}) => ({
  versao: 'v1:aceitar:abc',
  titulo: 'Bia continua depois dos dias grátis?',
  subtitulo: 'Confira antes de confirmar.',
  itens: [{ titulo: 'Preço', texto: 'R$ 197,00 por mês' }],
  botao: 'OK, quero continuar',
  registro: 'Vai ficar registrado: Ana, 11/12 às 10h00.',
  ...extra,
});
const payload = (extra = {}) => ({
  situacao: 'gratis',
  dias_restantes: 3,
  dias_gratis: 7,
  preco_mensal_centavos: 19700,
  moeda: 'BRL',
  janelas: { aceitar: janela() },
  quem_resolve: ['Ana Souza'],
  ...extra,
});

const corpo = () => document.body;
const achar = seletor => document.querySelector(seletor);

describe('JanelaDaCobranca (#3719)', () => {
  beforeAll(() => {
    HTMLDialogElement.prototype.showModal = vi.fn(function abrir() {
      this.setAttribute('open', '');
    });
    HTMLDialogElement.prototype.close = vi.fn(function fechar() {
      this.removeAttribute('open');
    });
  });
  beforeEach(() => {
    vi.clearAllMocks();
  });
  afterEach(() => {
    vi.useRealTimers();
    document.body.innerHTML = '';
  });

  const montar = async (tipo = 'aceitar') => {
    const wrapper = mount(JanelaDaCobranca, {
      attachTo: document.body,
      props: { agenteId: 7, nome: 'Bia' },
    });
    wrapper.vm.abrir(tipo);
    await flushPromises();
    return wrapper;
  };

  it('opens with the server text and saves with the version it showed', async () => {
    api.plano.mockResolvedValue({ data: { payload: payload() } });
    const aceito = payload({ aceite: { por: 'Ana' }, janelas: {} });
    api.aceitar.mockResolvedValue({ data: { payload: aceito } });
    const wrapper = await montar();

    expect(corpo().textContent).toContain(
      'Bia continua depois dos dias grátis?'
    );
    expect(achar('[data-janela-registro]').textContent).toContain(
      'Vai ficar registrado'
    );
    achar('[data-janela-confirmar]').click();
    await flushPromises();

    expect(api.aceitar).toHaveBeenCalledWith(7, 'v1:aceitar:abc');
    expect(wrapper.emitted('atualizado')).toEqual([[aceito]]);
    expect(HTMLDialogElement.prototype.close).toHaveBeenCalled();
  });

  // #3912 PR 3: a busca nova recusada pela pausa abre a janela; logo abaixo do título, a linha diz que a busca não foi
  // feita, e o subtítulo do servidor desce para cima dos itens.
  it('opened by a refused search (Prospecting): says the search was not run and that OK runs it', async () => {
    api.plano.mockResolvedValue({ data: { payload: payload() } });
    const fonte = { plano: api.plano, aceitar: api.aceitar, parar: vi.fn() };
    const wrapper = mount(JanelaDaCobranca, {
      attachTo: document.body,
      props: { nome: 'a Prospecção', fonte, proprio: 'PROSPECCAO' },
    });
    wrapper.vm.abrir('aceitar', { porBusca: true });
    await flushPromises();

    const dialogo = achar('dialog');
    expect(dialogo.textContent).toContain(
      'Sua busca não foi feita: as buscas novas estão em pausa. Toque em OK e ela começa na hora.'
    );
    expect(dialogo.textContent.indexOf('Sua busca não foi feita')).toBeLessThan(
      dialogo.textContent.indexOf(payload().janelas.aceitar.subtitulo)
    );
    expect(achar('[data-janela-subtitulo]').textContent).toContain(
      payload().janelas.aceitar.subtitulo
    );

    wrapper.vm.abrir('aceitar');
    await flushPromises();
    expect(achar('dialog').textContent).not.toContain(
      'Sua busca não foi feita'
    );
    expect(achar('[data-janela-subtitulo]')).toBeNull();
  });

  it('one tap only: a second tap while saving does not send again', async () => {
    api.plano.mockResolvedValue({ data: { payload: payload() } });
    api.aceitar.mockReturnValue(new Promise(() => {}));
    await montar();

    achar('[data-janela-confirmar]').click();
    await nextTick();
    achar('[data-janela-confirmar]').click();
    await nextTick();

    expect(api.aceitar).toHaveBeenCalledTimes(1);
    expect(achar('[data-janela-confirmar]').textContent).toContain('Guardando');
  });

  it('409: shows the new window with the notice, to check again', async () => {
    api.plano.mockResolvedValue({ data: { payload: payload() } });
    const nova = payload({
      janelas: { aceitar: janela({ versao: 'v1:aceitar:novo' }) },
    });
    api.aceitar.mockRejectedValue({
      response: {
        status: 409,
        data: { message: 'O preço mudou. Confira de novo.', payload: nova },
      },
    });
    const wrapper = await montar();

    achar('[data-janela-confirmar]').click();
    await flushPromises();

    expect(achar('[data-janela-mudou]').textContent).toContain('O preço mudou');
    // #3896: a janela rola; o aviso recebe o foco para não ficar fora da vista.
    expect(document.activeElement).toBe(achar('[data-janela-mudou]'));
    expect(wrapper.emitted('atualizado')).toEqual([[nova]]);
    api.aceitar.mockResolvedValue({ data: { payload: nova } });
    achar('[data-janela-confirmar]').click();
    await flushPromises();
    expect(api.aceitar).toHaveBeenLastCalledWith(7, 'v1:aceitar:novo');
  });

  it('refused (403): the server message and only close', async () => {
    api.plano.mockResolvedValue({ data: { payload: payload() } });
    api.aceitar.mockRejectedValue({
      response: {
        status: 403,
        data: { message: 'Só quem administra a conta confirma.' },
      },
    });
    await montar();

    achar('[data-janela-confirmar]').click();
    await flushPromises();

    expect(achar('[data-janela-recusada]').textContent).toContain(
      'Só quem administra'
    );
    expect(achar('[data-janela-confirmar]')).toBeNull();
    expect(achar('[data-janela-fechar]').textContent).toContain('Fechar');
    // #3849: os itens ensinam a confirmar de novo, o que essa pessoa não pode fazer.
    expect(achar('[data-janela-itens]')).toBeNull();
  });

  // #3849: na janela de parar, a recusa de quem não administra tem título curto e a mensagem do servidor embaixo.
  it('stop window refused (403): short title and the server message, nothing else', async () => {
    const parar = janela({ versao: 'v1:parar:xyz', botao: 'Parar a cobrança' });
    api.plano.mockResolvedValue({
      data: { payload: payload({ janelas: { parar } }) },
    });
    api.parar.mockRejectedValue({
      response: {
        status: 403,
        data: { message: 'Nada mudou na cobrança. Quem decide é Ana Souza.' },
      },
    });
    await montar('parar');

    achar('[data-janela-confirmar]').click();
    await flushPromises();

    const recusa = achar('[data-janela-recusada]').textContent;
    expect(recusa).toContain('Só quem administra a conta muda a cobrança');
    // O subtítulo da tentativa (o preço, o que vai acontecer) sai: o topo não contradiz a recusa.
    expect(corpo().textContent).not.toContain('Confira antes de confirmar.');
    expect(recusa).toContain(
      'Nada mudou na cobrança. Quem decide é Ana Souza.'
    );
    expect(achar('[data-janela-confirmar]')).toBeNull();
  });

  // #3849: quem deixou de administrar a conta com a janela aberta recebe 403; a faixa atrás se atualiza também.
  it('refused (403): reads the plan again so the page behind is up to date', async () => {
    const atual = payload({ janelas: {} });
    api.plano
      .mockResolvedValueOnce({ data: { payload: payload() } })
      .mockResolvedValueOnce({ data: { payload: atual } });
    api.aceitar.mockRejectedValue({
      response: { status: 403, data: { message: 'Só quem administra.' } },
    });
    const wrapper = await montar();

    achar('[data-janela-confirmar]').click();
    await flushPromises();

    expect(api.plano).toHaveBeenCalledTimes(2);
    expect(wrapper.emitted('atualizado')).toEqual([[atual]]);
    expect(achar('[data-janela-recusada]')).not.toBeNull();
  });

  it('network failure: says nothing was charged and tries again by itself', async () => {
    vi.useFakeTimers();
    api.plano.mockResolvedValue({ data: { payload: payload() } });
    api.aceitar.mockRejectedValueOnce(new Error('rede'));
    const aceito = payload({ janelas: {} });
    api.aceitar.mockResolvedValueOnce({ data: { payload: aceito } });
    const wrapper = await montar();

    achar('[data-janela-confirmar]').click();
    await flushPromises();
    const erro = achar('[data-janela-falhou]').textContent;
    expect(erro).toContain('Nada foi cobrado e Bia continua atendendo.');
    expect(erro).toContain('Deixe esta janela aberta');
    // #3896: enquanto vai tentar sozinha, o botão espera, com um recado só.
    const botao = achar('[data-janela-confirmar]');
    expect(botao.getAttribute('aria-busy')).toBe('true');
    expect(botao.textContent).toContain('Tentando de novo…');

    await vi.advanceTimersByTimeAsync(5000);
    await flushPromises();
    expect(api.aceitar).toHaveBeenCalledTimes(2);
    expect(wrapper.emitted('atualizado')).toEqual([[aceito]]);
  });

  it('lost answer, but the server saved it: the page updates and the window closes', async () => {
    const aceito = payload({ janelas: {} });
    api.plano
      .mockResolvedValueOnce({ data: { payload: payload() } })
      .mockResolvedValueOnce({ data: { payload: aceito } });
    api.aceitar.mockRejectedValue(new Error('rede'));
    const wrapper = await montar();

    achar('[data-janela-confirmar]').click();
    await flushPromises();

    expect(wrapper.emitted('atualizado')).toEqual([[aceito]]);
    expect(HTMLDialogElement.prototype.close).toHaveBeenCalled();
    expect(achar('[data-janela-falhou]')).toBeNull();
  });

  it('lost answer and the window changed meanwhile: shows the new one and does not send it by itself', async () => {
    vi.useFakeTimers();
    const nova = payload({
      janelas: { aceitar: janela({ versao: 'v1:aceitar:depois-da-parada' }) },
    });
    api.plano
      .mockResolvedValueOnce({ data: { payload: payload() } })
      .mockResolvedValueOnce({ data: { payload: nova } });
    api.aceitar.mockRejectedValue(new Error('rede'));
    await montar();

    achar('[data-janela-confirmar]').click();
    await flushPromises();
    await vi.advanceTimersByTimeAsync(60000);

    expect(api.aceitar).toHaveBeenCalledTimes(1);
    expect(achar('[data-janela-mudou]').textContent).toContain(
      'Confira de novo antes de confirmar'
    );
  });

  it('no answer at all: does not promise nothing changed, says we do not know yet', async () => {
    api.plano
      .mockResolvedValueOnce({ data: { payload: payload() } })
      .mockRejectedValueOnce(new Error('rede'));
    api.aceitar.mockRejectedValue(new Error('rede'));
    await montar();

    achar('[data-janela-confirmar]').click();
    await flushPromises();

    const erro = achar('[data-janela-falhou]').textContent;
    expect(erro).toContain('Ainda não sei se deu certo');
    expect(erro).toContain('Nada é cobrado duas vezes');
    expect(erro).not.toContain('Nada foi cobrado');
  });

  it('leaving the page while saving: a late failure does not send again', async () => {
    vi.useFakeTimers();
    let falhar;
    api.plano.mockResolvedValue({ data: { payload: payload() } });
    api.aceitar.mockReturnValueOnce(
      new Promise((_, reject) => {
        falhar = reject;
      })
    );
    const wrapper = await montar();

    achar('[data-janela-confirmar]').click();
    await nextTick();
    wrapper.unmount();
    falhar(new Error('rede'));
    await flushPromises();
    await vi.advanceTimersByTimeAsync(60000);

    expect(api.aceitar).toHaveBeenCalledTimes(1);
  });

  it('paused agent: the failure says it stays paused until the OK is saved', async () => {
    api.plano.mockResolvedValue({
      data: { payload: payload({ situacao: 'pausado' }) },
    });
    api.aceitar.mockRejectedValue(new Error('rede'));
    await montar();

    achar('[data-janela-confirmar]').click();
    await flushPromises();
    expect(achar('[data-janela-falhou]').textContent).toContain(
      'Bia continua em pausa até o seu OK ficar registrado.'
    );
  });

  it('could not open once: tries again by itself and opens (#3896)', async () => {
    vi.useFakeTimers();
    api.plano.mockRejectedValueOnce(new Error('rede'));
    api.plano.mockResolvedValueOnce({ data: { payload: payload() } });
    await montar();

    expect(achar('[data-janela-nao-abriu]')).toBeNull();
    await vi.advanceTimersByTimeAsync(1500);
    await flushPromises();
    expect(api.plano).toHaveBeenCalledTimes(2);
    expect(achar('[data-janela-itens]')).not.toBeNull();
  });

  it('could not open twice: nothing changed, with try again in the footer and focused', async () => {
    vi.useFakeTimers();
    api.plano.mockRejectedValueOnce(new Error('rede'));
    api.plano.mockRejectedValueOnce(new Error('rede'));
    api.plano.mockResolvedValueOnce({ data: { payload: payload() } });
    await montar();
    await vi.advanceTimersByTimeAsync(1500);
    await flushPromises();

    expect(achar('[data-janela-nao-abriu]').textContent).toContain(
      'Nada mudou'
    );
    const tentar = achar('[data-janela-tentar]');
    expect(document.activeElement).toBe(tentar);
    tentar.click();
    await flushPromises();
    expect(achar('[data-janela-itens]')).not.toBeNull();
    expect(achar('[data-janela-tentar]')).toBeNull();
  });

  it('refused: the title stops asking (#3896)', async () => {
    api.plano.mockResolvedValue({ data: { payload: payload() } });
    api.aceitar.mockRejectedValue({
      response: { status: 403, data: { message: 'Fale com Ana.' } },
    });
    await montar();
    achar('[data-janela-confirmar]').click();
    await flushPromises();
    expect(corpo().textContent).toContain('Cobrança de Bia');
    expect(corpo().textContent).not.toContain(
      'Bia continua depois dos dias grátis?'
    );
  });

  it('a stale opening that fails later does not cancel the retry of the open window (#3896)', async () => {
    vi.useFakeTimers();
    let falharPrimeira;
    api.plano.mockImplementationOnce(
      () =>
        new Promise((_, rejeitar) => {
          falharPrimeira = rejeitar;
        })
    );
    api.plano.mockResolvedValue({ data: { payload: payload() } });
    api.aceitar.mockRejectedValue(new Error('rede'));
    const wrapper = await montar();

    wrapper.vm.fechar();
    wrapper.vm.abrir('aceitar');
    await flushPromises();
    achar('[data-janela-confirmar]').click();
    await flushPromises();
    expect(api.aceitar).toHaveBeenCalledTimes(1);

    falharPrimeira(new Error('rede'));
    await flushPromises();
    await vi.advanceTimersByTimeAsync(5000);
    await flushPromises();
    expect(api.aceitar).toHaveBeenCalledTimes(2);
  });

  it('each item shows the icon the server names; an unknown name shows none (#3896)', async () => {
    api.plano.mockResolvedValue({
      data: {
        payload: payload({
          janelas: {
            aceitar: janela({
              itens: [
                {
                  titulo: 'Depois, entra em pausa',
                  texto: 'x',
                  icone: 'pausa',
                },
                { titulo: 'Outro', texto: 'y', icone: 'nao-existe' },
              ],
            }),
          },
        }),
      },
    });
    await montar();
    const itens = document.querySelectorAll('[data-janela-itens] li');
    expect(itens[0].querySelector('.i-lucide-circle-pause')).not.toBeNull();
    expect(itens[1].querySelector('[aria-hidden="true"]')).toBeNull();
  });

  it('stop uses the stop window and the stop call', async () => {
    const parar = janela({ versao: 'v1:parar:xyz', botao: 'Parar a cobrança' });
    api.plano.mockResolvedValue({
      data: { payload: payload({ janelas: { parar } }) },
    });
    api.parar.mockResolvedValue({ data: { payload: payload() } });
    await montar('parar');

    achar('[data-janela-confirmar]').click();
    await flushPromises();
    expect(api.parar).toHaveBeenCalledWith(7, 'v1:parar:xyz');
  });

  // #3849: "Voltar" ao lado de "confirmar a cobrança de novo" lia como "voltar a cobrança". Na janela de parar, o
  // botão de fechar diz o que faz; nas outras, continua como era.
  it('stop window: the close button says "Não parar" and closes without stopping', async () => {
    const parar = janela({ versao: 'v1:parar:xyz', botao: 'Parar a cobrança' });
    api.plano.mockResolvedValue({
      data: { payload: payload({ janelas: { parar } }) },
    });
    await montar('parar');

    const fechar = achar('[data-janela-fechar]').textContent.trim();
    expect(fechar).toBe('Não parar');
    achar('[data-janela-fechar]').click();
    await flushPromises();
    expect(api.parar).not.toHaveBeenCalled();
    expect(achar('dialog[open]')).toBeNull();
  });

  it('stop window: while saving, the button says "Parando…", never "Guardando…"', async () => {
    const parar = janela({ versao: 'v1:parar:xyz', botao: 'Parar a cobrança' });
    api.plano.mockResolvedValue({
      data: { payload: payload({ janelas: { parar } }) },
    });
    api.parar.mockReturnValue(new Promise(() => {}));
    await montar('parar');

    achar('[data-janela-confirmar]').click();
    await nextTick();
    const botao = achar('[data-janela-confirmar]').textContent;
    expect(botao).toContain('Parando');
    expect(botao).not.toContain('Guardando');
  });

  it('the other windows keep their close button: "Agora não" to accept, "Fechar" after a refusal', async () => {
    api.plano.mockResolvedValue({ data: { payload: payload() } });
    api.aceitar.mockRejectedValue({
      response: { status: 403, data: { message: 'Só quem administra.' } },
    });
    await montar();

    expect(achar('[data-janela-fechar]').textContent.trim()).toBe('Agora não');
    achar('[data-janela-confirmar]').click();
    await flushPromises();
    expect(achar('[data-janela-fechar]').textContent.trim()).toBe('Fechar');
  });

  it('window no longer valid (another tab already confirmed): updates the page and closes', async () => {
    const aceito = payload({ janelas: {} });
    api.plano.mockResolvedValue({ data: { payload: aceito } });
    const wrapper = await montar();

    expect(wrapper.emitted('atualizado')).toEqual([[aceito]]);
    expect(HTMLDialogElement.prototype.close).toHaveBeenCalled();
  });
});

describe('PlanoNaPagina (#3719)', () => {
  afterEach(() => {
    admin.valor = true;
    document.body.innerHTML = '';
  });

  it('who does not manage the account sees the names of who does', async () => {
    admin.valor = false;
    api.plano.mockResolvedValue({
      data: { payload: payload({ quem_resolve: ['Ana Souza'] }) },
    });
    const wrapper = mount(PlanoNaPagina, {
      props: { agenteId: 7, nome: 'Bia', plano: payload() },
    });
    await flushPromises();

    expect(wrapper.get('[data-pedido-plano]').text()).toContain('Ana Souza');
    expect(wrapper.find('[data-acao-plano]').exists()).toBe(false);
  });

  // #3849: quem deixou de administrar com a janela aberta recebe 403. O plano relido traz `pode_mudar: false`, e a
  // faixa passa a dizer quem administra, com o recado; a recusa continua na janela até a pessoa fechar.
  it('after a 403, the banner follows the server: no button, who manages the account', async () => {
    api.plano
      .mockResolvedValueOnce({ data: { payload: payload() } })
      .mockResolvedValueOnce({
        data: {
          payload: payload({
            pode_mudar: false,
            janelas: {},
            quem_resolve: ['Ana Souza'],
          }),
        },
      });
    api.aceitar.mockRejectedValue({
      response: { status: 403, data: { message: 'Só quem administra.' } },
    });
    const wrapper = mount(PlanoNaPagina, {
      attachTo: document.body,
      props: { agenteId: 7, nome: 'Bia', plano: payload() },
    });
    await flushPromises();

    await wrapper.get('[data-acao-plano]').trigger('click');
    await flushPromises();
    achar('[data-janela-confirmar]').click();
    await flushPromises();

    expect(wrapper.find('[data-acao-plano]').exists()).toBe(false);
    expect(wrapper.get('[data-pedido-plano]').text()).toContain('Ana Souza');
    expect(achar('[data-janela-recusada]').textContent).toContain(
      'Só quem administra'
    );
  });

  it('without the names, still says who to ask', async () => {
    admin.valor = false;
    api.plano.mockRejectedValue(new Error('rede'));
    const wrapper = mount(PlanoNaPagina, {
      props: { agenteId: 7, nome: 'Bia', plano: payload() },
    });
    await flushPromises();

    expect(wrapper.get('[data-pedido-plano]').text()).toContain(
      'quem administra a conta'
    );
  });
});
