import { flushPromises } from '@vue/test-utils';
import { computed, effectScope, ref } from 'vue';
import ComentariosIaAPI from 'dashboard/api/comentariosIa';
import {
  ESPERA_DA_FILA,
  ESPERA_DO_PRIVADO,
  useCuidado,
  useResumo,
} from '../useCuidado';
import { PRAZO_DA_CHAMADA_MS } from '../comPrazo';
import { lendoAgora } from '../filaDoCuidado';

// #2212: o cuidado de um post vem do Painel do servidor; as escritas regravam e devolvem o Painel novo.
vi.mock('dashboard/api/comentariosIa', () => ({
  default: {
    getCuidado: vi.fn(),
    saveCuidado: vi.fn(),
    previa: vi.fn(),
    rascunho: vi.fn(),
    lerAntigos: vi.fn(),
    mandarPrivado: vi.fn(),
    mandarDeNovo: vi.fn(),
    mandarATodos: vi.fn(),
    promessa: vi.fn(),
    getResumo: vi.fn(),
    foto: vi.fn(),
    corrigirFoto: vi.fn(),
  },
}));

const alvo = { kind: 'post', id: '1790', perfil: 'instagram-7' };
const painel = (extra = {}) => ({
  status: 'ready',
  network: 'instagram',
  private_available: true,
  care: 'on',
  message: 'Oi! O catálogo: loja.com',
  para_quem: 'Quem pedir o link',
  phrases: ['Te mandei no privado!', 'Olha o privado!'],
  read_old: false,
  results: { sent: 2, replied: 1, skipped: 0 },
  unanswered: 3,
  older: 1,
  to_see: [],
  hidden: [],
  ...extra,
});
const falha = (status, data) =>
  Object.assign(new Error('x'), { response: { status, data } });
const pendente = () => {
  let resolver;
  const promessa = new Promise(resolve => {
    resolver = resolve;
  });
  return [promessa, valor => resolver(valor)];
};

describe('useCuidado (#2212)', () => {
  beforeEach(() => vi.clearAllMocks());

  it('lê o Painel do alvo e para de carregar', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel() });
    const cuidado = useCuidado(alvo);
    expect(cuidado.carregando.value).toBe(true);
    await flushPromises();

    expect(ComentariosIaAPI.getCuidado).toHaveBeenCalledWith(alvo);
    expect(cuidado.painel.value.care).toBe('on');
    expect(cuidado.carregando.value).toBe(false);
    expect(cuidado.erro.value).toBeNull();
  });

  it.each([
    [403, 'acesso'],
    [404, 'sumiu'],
    [500, 'rede'],
  ])('erro %s vira %s', async (status, erro) => {
    ComentariosIaAPI.getCuidado.mockRejectedValue(falha(status));
    const cuidado = useCuidado(alvo);
    await flushPromises();

    expect(cuidado.erro.value).toBe(erro);
    expect(cuidado.motivo.value).toBeNull();
    expect(cuidado.painel.value).toBeNull();
  });

  it.each([
    [422, 'no_post'],
    [422, 'no_inbox'],
    [422, 'meta_unavailable'],
    [422, 'needs_login'],
    [404, 'not_connected'],
    [404, 'ad_not_found'],
  ])('erro %s com %s: o motivo vem do servidor', async (status, codigo) => {
    ComentariosIaAPI.getCuidado.mockRejectedValue(
      falha(status, { error: codigo })
    );
    const cuidado = useCuidado(alvo);
    await flushPromises();

    expect(cuidado.motivo.value).toBe(codigo);
  });

  it('código que a tela não explica fica sem motivo', async () => {
    ComentariosIaAPI.getCuidado.mockRejectedValue(
      falha(403, { error: 'not_inbox_member' })
    );
    const cuidado = useCuidado(alvo);
    await flushPromises();

    expect(cuidado.erro.value).toBe('acesso');
    expect(cuidado.motivo.value).toBeNull();
  });

  it('sem alvo (flag desligada), não lê nada', async () => {
    useCuidado(null);
    useResumo(() => null);
    await flushPromises();

    expect(ComentariosIaAPI.getCuidado).not.toHaveBeenCalled();
    expect(ComentariosIaAPI.getResumo).not.toHaveBeenCalled();
  });

  it('trocar de alvo lê o novo, e só a leitura mais nova vale', async () => {
    let primeira;
    ComentariosIaAPI.getCuidado
      .mockReturnValueOnce(
        new Promise(resolve => {
          primeira = resolve;
        })
      )
      .mockResolvedValueOnce({ data: painel({ care: 'paused' }) });
    const atual = ref(alvo);
    const cuidado = useCuidado(atual);
    atual.value = { ...alvo, id: '1791' };
    await flushPromises();
    primeira({ data: painel({ care: 'off' }) });
    await flushPromises();

    expect(ComentariosIaAPI.getCuidado).toHaveBeenLastCalledWith({
      ...alvo,
      id: '1791',
    });
    expect(cuidado.painel.value.care).toBe('paused');
  });

  it('trocar de alvo tira o Painel do anterior da tela enquanto lê o novo', async () => {
    const [segunda, responderSegunda] = pendente();
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({ data: painel({ message: 'Texto do A' }) })
      .mockReturnValueOnce(segunda);
    const atual = ref(alvo);
    const cuidado = useCuidado(atual);
    await flushPromises();
    expect(cuidado.painel.value.message).toBe('Texto do A');

    atual.value = { ...alvo, id: '1791' };
    await flushPromises();
    expect(cuidado.painel.value).toBeNull();
    expect(cuidado.carregando.value).toBe(true);

    responderSegunda({ data: painel({ message: 'Texto do B' }) });
    await flushPromises();
    expect(cuidado.painel.value.message).toBe('Texto do B');
  });

  it('ler de novo o mesmo alvo mantém o Painel na tela', async () => {
    const [segunda] = pendente();
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({ data: painel() })
      .mockReturnValueOnce(segunda);
    const cuidado = useCuidado(alvo);
    await flushPromises();

    cuidado.carregar();
    expect(cuidado.painel.value.care).toBe('on');
  });

  it('a resposta de uma escrita do alvo anterior não entra no Painel do novo', async () => {
    const [gravando, responderGravacao] = pendente();
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({ data: painel({ message: 'Texto do A' }) })
      .mockResolvedValueOnce({ data: painel({ message: 'Texto do B' }) });
    ComentariosIaAPI.saveCuidado.mockReturnValueOnce(gravando);
    const atual = ref(alvo);
    const cuidado = useCuidado(atual);
    await flushPromises();

    const salvo = cuidado.pausar();
    atual.value = { ...alvo, id: '1791' };
    await flushPromises();
    responderGravacao({
      data: painel({ message: 'Texto do A', care: 'paused' }),
    });
    await salvo;

    expect(cuidado.painel.value.message).toBe('Texto do B');
    expect(cuidado.painel.value.care).toBe('on');
  });

  it.each([
    [falha(403), 'acesso'],
    [falha(422, { error: 'invalid_message' }), 'invalid_message'],
    [falha(422, { error: 'invalid_para_quem' }), 'invalid_para_quem'],
    [falha(422, { error: 'invalid_status' }), 'rede'],
    [falha(500), 'rede'],
    [new Error('sem rede'), 'rede'],
  ])('escrita que falha diz o porquê (%#)', async (erro, motivo) => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel() });
    ComentariosIaAPI.saveCuidado
      .mockRejectedValueOnce(erro)
      .mockResolvedValueOnce({ data: painel() });
    const cuidado = useCuidado(alvo);
    await flushPromises();

    expect(await cuidado.pausar()).toBe(false);
    expect(cuidado.falhaAoSalvar.value).toBe(motivo);
    expect(await cuidado.voltar()).toBe(true);
    expect(cuidado.falhaAoSalvar.value).toBeNull();
  });

  it('salvar grava o corpo do contrato e guarda o Painel novo', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({ care: 'off' }),
    });
    ComentariosIaAPI.saveCuidado.mockResolvedValue({ data: painel() });
    const cuidado = useCuidado(alvo);
    await flushPromises();

    const valeu = await cuidado.salvar({
      message: 'Oi!',
      paraQuem: 'Quem perguntar o preço',
      phrases: ['Te mandei!'],
      status: 'on',
      quem: { modes: ['private'], agent_id: 7 },
    });

    expect(valeu).toBe(true);
    expect(ComentariosIaAPI.saveCuidado).toHaveBeenCalledWith(alvo, {
      message: 'Oi!',
      paraQuem: 'Quem perguntar o preço',
      phrases: ['Te mandei!'],
      status: 'on',
      quem: { modes: ['private'], agent_id: 7 },
    });
    expect(cuidado.painel.value.care).toBe('on');
    expect(cuidado.salvando.value).toBe(false);
  });

  it('pausar e voltar regravam o que está guardado, com outro status', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel() });
    ComentariosIaAPI.saveCuidado.mockResolvedValue({
      data: painel({ care: 'paused' }),
    });
    const cuidado = useCuidado(alvo);
    await flushPromises();

    await cuidado.pausar();
    expect(ComentariosIaAPI.saveCuidado).toHaveBeenLastCalledWith(alvo, {
      message: 'Oi! O catálogo: loja.com',
      paraQuem: 'Quem pedir o link',
      phrases: ['Te mandei no privado!', 'Olha o privado!'],
      status: 'paused',
    });
    expect(cuidado.painel.value.care).toBe('paused');

    await cuidado.voltar();
    expect(ComentariosIaAPI.saveCuidado.mock.lastCall[1].status).toBe('on');
  });

  it('escrita que falha devolve false e mantém o Painel', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel() });
    ComentariosIaAPI.saveCuidado.mockRejectedValue(falha(422));
    const cuidado = useCuidado(alvo);
    await flushPromises();

    expect(await cuidado.pausar()).toBe(false);
    expect(cuidado.painel.value.care).toBe('on');
    expect(cuidado.salvando.value).toBe(false);
  });

  it('a prévia devolve os exemplos, ou null quando falha', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel() });
    const exemplos = { recebe: { sample: true }, nao: null };
    ComentariosIaAPI.previa
      .mockResolvedValueOnce({ data: exemplos })
      .mockRejectedValueOnce(falha(500));
    const cuidado = useCuidado(alvo);
    await flushPromises();

    const quem = { modes: ['comment'], agent_id: null };
    const escrita = { assuntoProibido: '', tom: '' };
    expect(
      await cuidado.previa('Quem pedir o link', escrita, quem, 'Oi!')
    ).toEqual(exemplos);
    expect(ComentariosIaAPI.previa).toHaveBeenCalledWith(alvo, {
      paraQuem: 'Quem pedir o link',
      escrita,
      quem,
      mensagem: 'Oi!',
    });
    expect(await cuidado.previa('Quem pedir o link')).toBeNull();
  });

  it('o começo da mensagem: o texto pronto, ou vazio quando o post não oferece nada ou a IA falha', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel() });
    ComentariosIaAPI.rascunho
      .mockResolvedValueOnce({
        data: { status: 'ready', message: 'Oi! Sai por R$ 29.' },
      })
      .mockResolvedValueOnce({ data: { status: 'no_offer' } })
      .mockRejectedValueOnce(falha(422, { error: 'ai_unavailable' }));
    const cuidado = useCuidado(alvo);
    await flushPromises();

    expect(await cuidado.rascunho()).toBe('Oi! Sai por R$ 29.');
    expect(ComentariosIaAPI.rascunho).toHaveBeenCalledWith(alvo);
    expect(await cuidado.rascunho()).toBe('');
    expect(await cuidado.rascunho()).toBe('');
  });

  it('o começo da mensagem não é pedido no anúncio: ele abre vazio', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel() });
    const cuidado = useCuidado({ kind: 'ad', id: '120' });
    await flushPromises();

    expect(await cuidado.rascunho()).toBe('');
    expect(ComentariosIaAPI.rascunho).not.toHaveBeenCalled();
  });

  it('ler e mandar põe na fila e lê o Painel de novo', async () => {
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({ data: painel() })
      .mockResolvedValueOnce({ data: painel({ read_old: true }) });
    ComentariosIaAPI.lerAntigos.mockResolvedValue({ data: { queued: 3 } });
    const cuidado = useCuidado(alvo);
    await flushPromises();

    expect(await cuidado.lerAntigos()).toBe(true);
    expect(ComentariosIaAPI.lerAntigos).toHaveBeenCalledWith(alvo);
    expect(ComentariosIaAPI.getCuidado).toHaveBeenCalledTimes(2);
    expect(cuidado.painel.value.read_old).toBe(true);
  });

  it('ler e mandar que falha não relê', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel() });
    ComentariosIaAPI.lerAntigos.mockRejectedValue(falha(500));
    const cuidado = useCuidado(alvo);
    await flushPromises();

    expect(await cuidado.lerAntigos()).toBe(false);
    expect(ComentariosIaAPI.getCuidado).toHaveBeenCalledTimes(1);
  });
});

describe('useCuidado: a foto do post no passo 1 (#2454)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel() });
  });

  it('pede a leitura da foto e devolve o que o servidor viu', async () => {
    const lida = { status: 'ready', text: 'Um bolo', corrected: false };
    ComentariosIaAPI.foto.mockResolvedValue({ data: lida });
    const cuidado = useCuidado(alvo);

    expect(await cuidado.foto()).toEqual(lida);
    expect(ComentariosIaAPI.foto).toHaveBeenCalledWith(alvo);
  });

  it('corrige com o texto do dono', async () => {
    const corrigida = { status: 'ready', text: 'Bolo de vó', corrected: true };
    ComentariosIaAPI.corrigirFoto.mockResolvedValue({ data: corrigida });
    const cuidado = useCuidado(alvo);

    expect(await cuidado.corrigirFoto('Bolo de vó')).toEqual(corrigida);
    expect(ComentariosIaAPI.corrigirFoto).toHaveBeenCalledWith(
      alvo,
      'Bolo de vó'
    );
  });

  it('falha na ida (rede, 404 sem a flag, 403): null, sem quebrar o passo 1', async () => {
    ComentariosIaAPI.foto.mockRejectedValue(falha(500));
    ComentariosIaAPI.corrigirFoto.mockRejectedValue(falha(403));
    const cuidado = useCuidado(alvo);

    expect(await cuidado.foto()).toBeNull();
    expect(await cuidado.corrigirFoto('x')).toBeNull();
  });
});

describe('useResumo (#2212, #2454)', () => {
  beforeEach(() => vi.clearAllMocks());

  it('lê os números do código (esperam e cabem no privado) e marca a falha', async () => {
    ComentariosIaAPI.getResumo
      .mockResolvedValueOnce({
        data: { status: 'ready', waiting: 17, private_window: 12 },
      })
      .mockRejectedValueOnce(falha(500));
    const resumo = useResumo(alvo);
    await flushPromises();

    expect(resumo.resumo.value).toEqual({
      status: 'ready',
      waiting: 17,
      private_window: 12,
    });
    expect(resumo.carregando.value).toBe(false);
    expect(resumo.falhou.value).toBe(false);

    await resumo.carregar();
    expect(resumo.falhou.value).toBe(true);
    expect(resumo.carregando.value).toBe(false);
  });

  it('uma leitura só: sem IA, o servidor responde na hora e a tela não pergunta de novo', async () => {
    vi.useFakeTimers();
    ComentariosIaAPI.getResumo.mockResolvedValue({
      data: { status: 'ready', waiting: 3, private_window: 2 },
    });
    useResumo(alvo);
    await flushPromises();
    await vi.advanceTimersByTimeAsync(60000);
    vi.useRealTimers();

    expect(ComentariosIaAPI.getResumo).toHaveBeenCalledTimes(1);
  });

  it('leitura que não ficou pronta (sem acesso) chega como resumo', async () => {
    ComentariosIaAPI.getResumo.mockResolvedValue({
      data: { status: 'needs_permission' },
    });
    const resumo = useResumo(alvo);
    await flushPromises();

    expect(resumo.resumo.value.status).toBe('needs_permission');
    expect(resumo.carregando.value).toBe(false);
  });

  it('trocar de alvo tira o resumo do anterior da tela', async () => {
    const [segunda] = pendente();
    ComentariosIaAPI.getResumo
      .mockResolvedValueOnce({ data: { status: 'ready', waiting: 2 } })
      .mockReturnValueOnce(segunda);
    const atual = ref(alvo);
    const resumo = useResumo(atual);
    await flushPromises();

    atual.value = { ...alvo, id: '1791' };
    await flushPromises();
    expect(resumo.resumo.value).toBeNull();
    expect(resumo.carregando.value).toBe(true);
  });

  it('só a leitura mais nova vale: a resposta atrasada do alvo anterior não entra', async () => {
    const [primeira, responderPrimeira] = pendente();
    ComentariosIaAPI.getResumo
      .mockReturnValueOnce(primeira)
      .mockResolvedValueOnce({ data: { status: 'ready', waiting: 5 } });
    const atual = ref(alvo);
    const resumo = useResumo(atual);
    await flushPromises();

    atual.value = { ...alvo, id: '1791' };
    await flushPromises();
    responderPrimeira({ data: { status: 'ready', waiting: 1 } });
    await flushPromises();

    expect(resumo.resumo.value.waiting).toBe(5);
  });

  it('o mesmo alvo pronto fica na tela enquanto é relido', async () => {
    const [segunda] = pendente();
    ComentariosIaAPI.getResumo
      .mockResolvedValueOnce({ data: { status: 'ready', waiting: 4 } })
      .mockReturnValueOnce(segunda);
    const resumo = useResumo(alvo);
    await flushPromises();

    resumo.carregar();
    await flushPromises();
    expect(resumo.resumo.value.waiting).toBe(4);
    expect(resumo.carregando.value).toBe(true);
  });
});

// #3489: "Chamar no privado" no comentário que ficou com o dono.
describe('useCuidado: o privado do agente (#3489)', () => {
  const item = (kind = 'unread', extra = {}) => ({
    id: 'c-1',
    network: 'instagram',
    author: 'rany',
    text: 'Music',
    kind,
    can_send_private: true,
    owner_tried_at: null,
    ...extra,
  });

  beforeEach(() => {
    vi.clearAllMocks();
    vi.useFakeTimers();
  });
  afterEach(() => {
    vi.useRealTimers();
  });

  const montar = async (to_see = [item()]) => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel({ to_see }) });
    const cuidado = useCuidado(alvo);
    await flushPromises();
    return cuidado;
  };
  const aceito = () =>
    ComentariosIaAPI.mandarPrivado.mockResolvedValue({
      data: { queued: true },
    });
  const lista = to_see =>
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel({ to_see }) });

  it('pedido aceito: fica na fila, e quando o comentário sai da lista o resultado fica guardado', async () => {
    aceito();
    const cuidado = await montar();

    expect(await cuidado.mandarPrivado('c-1')).toBe(true);
    expect(ComentariosIaAPI.mandarPrivado).toHaveBeenCalledWith(alvo, 'c-1');
    expect(cuidado.privados.value['c-1']).toMatchObject({
      fase: 'na_fila',
      antes: null,
      autor: 'rany',
    });

    // O envio saiu: o comentário deixou a lista.
    lista([]);
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);
    expect(ComentariosIaAPI.getCuidado).toHaveBeenCalledTimes(2);
    expect(cuidado.privados.value['c-1']).toEqual({
      fase: 'saiu',
      autor: 'rany',
      network: 'instagram',
    });
  });

  it('leitura que não é completa (Meta fora do ar, uma rede só): o comentário que sumiu não vira "saiu"', async () => {
    aceito();
    const cuidado = await montar();
    await cuidado.mandarPrivado('c-1');

    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({ status: 'meta_unavailable', to_see: [] }),
    });
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);
    expect(cuidado.privados.value['c-1'].fase).toBe('na_fila');

    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        to_see: [],
        network_status: { instagram: 'ready', facebook: 'meta_unavailable' },
      }),
    });
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);
    expect(cuidado.privados.value['c-1'].fase).toBe('na_fila');

    // #4059: a Meta falhou no meio da lista.
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({ to_see: [], unread_recent: 'failed' }),
    });
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);
    expect(cuidado.privados.value['c-1'].fase).toBe('na_fila');

    lista([]);
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);
    expect(cuidado.privados.value['c-1'].fase).toBe('saiu');
  });

  it.each([
    ['a página que falhou', { unread_recent: 'failed' }],
    ['a Meta fora do ar', { status: 'meta_unavailable' }],
  ])(
    'a leitura nunca vem inteira (%s): passada a espera, o pedido some sem dizer que saiu, e nada fica lendo',
    async (_, falta) => {
      aceito();
      const cuidado = await montar();
      await cuidado.mandarPrivado('c-1');
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: painel({ to_see: [], ...falta }),
      });

      await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.ate - 1000);
      expect(cuidado.privados.value['c-1'].fase).toBe('na_fila');
      await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada * 2);
      expect(cuidado.privados.value).toEqual({});

      ComentariosIaAPI.getCuidado.mockClear();
      await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.ate);
      expect(ComentariosIaAPI.getCuidado).not.toHaveBeenCalled();
    }
  );

  it('a leitura não veio inteira, mas o comentário está na fila do limite: quem o conta é o aviso da fila', async () => {
    aceito();
    const cuidado = await montar();
    await cuidado.mandarPrivado('c-1');
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({
        to_see: [],
        unread_recent: 'failed',
        queue: { waiting: 0, retrying: ['c-1'], hours: 1, retried: 0 },
      }),
    });

    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);
    expect(cuidado.privados.value).toEqual({});
    expect(cuidado.painel.value.queue.retrying).toEqual(['c-1']);
  });

  it('a tela fecha com a leitura do pedido em andamento: nenhuma outra é armada', async () => {
    aceito();
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({ to_see: [item()] }),
    });
    const escopo = effectScope();
    const cuidado = escopo.run(() => useCuidado(alvo));
    await flushPromises();
    await cuidado.mandarPrivado('c-1');
    const [leitura, responder] = pendente();
    ComentariosIaAPI.getCuidado.mockReturnValueOnce(leitura);
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);

    escopo.stop();
    responder({ data: painel({ to_see: [item()] }) });
    ComentariosIaAPI.getCuidado.mockClear();
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.ate);
    expect(ComentariosIaAPI.getCuidado).not.toHaveBeenCalled();
  });

  it('mais comentários recentes do que o teto da leitura: só o que ela alcançou vira "saiu"', async () => {
    const comentadoAs = async created_time => {
      const cuidado = await montar([item('unread', { created_time })]);
      await cuidado.mandarPrivado('c-1');
      ComentariosIaAPI.getCuidado.mockResolvedValue({
        data: painel({
          to_see: [],
          unread_recent: 'limit',
          read_until: '2026-12-20T12:00:00Z',
        }),
      });
      await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);
      return cuidado;
    };
    aceito();
    let cuidado = await comentadoAs('2026-12-20T10:00:00Z');
    expect(cuidado.privados.value['c-1'].fase).toBe('na_fila');
    // Passada a espera, a tela não afirma nada.
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.ate);
    expect(cuidado.privados.value['c-1']).toBeUndefined();

    cuidado = await comentadoAs('2026-12-20T14:00:00Z');
    expect(cuidado.privados.value['c-1'].fase).toBe('saiu');
  });

  it('outro toque já pôs o pedido na fila (in_progress): a tela acompanha, sem mostrar recusa', async () => {
    ComentariosIaAPI.mandarPrivado.mockRejectedValue(
      falha(422, { error: 'in_progress' })
    );
    const cuidado = await montar();

    expect(await cuidado.mandarPrivado('c-1')).toBe(true);
    expect(cuidado.privados.value['c-1']).toMatchObject({ fase: 'na_fila' });
  });

  it('o job terminou e o comentário continua: o motivo real, pelo desfecho que o servidor gravou', async () => {
    aceito();
    const cuidado = await montar();
    await cuidado.mandarPrivado('c-1');

    lista([item('failed', { owner_tried_at: '2026-12-08T10:00:00Z' })]);
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);

    expect(cuidado.privados.value['c-1']).toMatchObject({
      fase: 'recusou',
      erro: 'meta_recusou',
    });
    expect(cuidado.painel.value.to_see[0].kind).toBe('failed');
  });

  it.each([
    ['unsure', 'unsure'],
    ['unread', 'nao_saiu'],
  ])(
    'o job terminou com o comentário em "%s": erro "%s"',
    async (kind, erro) => {
      aceito();
      const cuidado = await montar();
      await cuidado.mandarPrivado('c-1');

      lista([item(kind, { owner_tried_at: '2026-12-08T10:00:00Z' })]);
      await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);

      expect(cuidado.privados.value['c-1']).toMatchObject({
        fase: 'recusou',
        erro,
      });
    }
  );

  it('o job ainda não rodou depois do prazo: o botão volta com "demorou", e nada fica lendo', async () => {
    aceito();
    const cuidado = await montar();

    await cuidado.mandarPrivado('c-1');
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.ate - 1000);
    expect(cuidado.privados.value['c-1'].fase).toBe('na_fila');
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada * 2);

    expect(cuidado.privados.value['c-1']).toMatchObject({
      fase: 'recusou',
      erro: 'demorou',
    });
    ComentariosIaAPI.getCuidado.mockClear();
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.ate);
    expect(ComentariosIaAPI.getCuidado).not.toHaveBeenCalled();
  });

  it('a hora do desfecho que o servidor já mostrava antes do toque não vale como resposta deste pedido', async () => {
    aceito();
    const antes = '2026-12-08T09:00:00Z';
    const cuidado = await montar([item('failed', { owner_tried_at: antes })]);

    await cuidado.mandarPrivado('c-1');
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);

    expect(cuidado.privados.value['c-1']).toMatchObject({
      fase: 'na_fila',
      antes,
    });
  });

  it('segundo toque enquanto envia ou na fila: não pede de novo', async () => {
    aceito();
    const cuidado = await montar();

    await cuidado.mandarPrivado('c-1');
    expect(await cuidado.mandarPrivado('c-1')).toBe(false);

    expect(ComentariosIaAPI.mandarPrivado).toHaveBeenCalledTimes(1);
    expect(cuidado.privados.value['c-1'].fase).toBe('na_fila');
  });

  it('a leitura de acompanhamento que falha não troca a lista por um erro, e a seguinte tenta de novo', async () => {
    aceito();
    const cuidado = await montar();

    await cuidado.mandarPrivado('c-1');
    ComentariosIaAPI.getCuidado.mockRejectedValueOnce(falha(500));
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);

    expect(cuidado.erro.value).toBeNull();
    expect(cuidado.painel.value.to_see).toHaveLength(1);
    expect(cuidado.privados.value['c-1'].fase).toBe('na_fila');

    lista([]);
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);
    expect(cuidado.privados.value['c-1'].fase).toBe('saiu');
  });

  it('dois comentários pedidos em momentos diferentes: cada um tem o seu prazo', async () => {
    aceito();
    const cuidado = await montar([item(), { ...item(), id: 'c-2' }]);

    await cuidado.mandarPrivado('c-1');
    await vi.advanceTimersByTimeAsync(60000);
    await cuidado.mandarPrivado('c-2');
    await vi.advanceTimersByTimeAsync(45000);

    expect(cuidado.privados.value['c-1'].erro).toBe('demorou');
    expect(cuidado.privados.value['c-2'].fase).toBe('na_fila');
  });

  it.each([
    [422, 'meta_unavailable', 'meta_unavailable'],
    [422, 'needs_login', 'needs_login'],
    [422, 'ai_working', 'ai_working'],
    [422, 'codigo_novo', 'outro'],
    [404, undefined, 'outro'],
    [403, undefined, 'acesso'],
    [500, undefined, 'servidor'],
    [503, 'meta_unavailable', 'servidor'],
  ])(
    'recusa %s %s vira "%s" e o cartão guarda o motivo, sem reler o Painel',
    async (status, error, erro) => {
      ComentariosIaAPI.mandarPrivado.mockRejectedValue(
        falha(status, { error })
      );
      const cuidado = await montar();
      ComentariosIaAPI.getCuidado.mockClear();

      expect(await cuidado.mandarPrivado('c-1')).toBe(false);
      await flushPromises();

      expect(cuidado.privados.value['c-1']).toMatchObject({
        fase: 'recusou',
        erro,
      });
      expect(ComentariosIaAPI.getCuidado).not.toHaveBeenCalled();
    }
  );

  it('sem resposta nenhuma (a rede caiu): "rede"', async () => {
    ComentariosIaAPI.mandarPrivado.mockRejectedValue(new Error('Network'));
    const cuidado = await montar();

    await cuidado.mandarPrivado('c-1');

    expect(cuidado.privados.value['c-1'].erro).toBe('rede');
  });

  describe('recusa por o comentário não valer mais', () => {
    const recusar = codigo =>
      ComentariosIaAPI.mandarPrivado.mockRejectedValue(
        falha(422, { error: codigo })
      );

    it.each(['not_waiting', 'comment_not_found', 'already_sent', 'too_old'])(
      '%s com o comentário fora da lista: aviso fixo, que não morre com o cartão',
      async codigo => {
        recusar(codigo);
        const cuidado = await montar();
        lista([]);

        await cuidado.mandarPrivado('c-1');
        await flushPromises();

        expect(cuidado.privados.value['c-1']).toMatchObject({
          fase: 'sumiu',
          autor: 'rany',
        });
      }
    );

    it('com o comentário ainda na lista e o botão liberado de novo: o estado guardado não esconde o botão', async () => {
      recusar('already_sent');
      const cuidado = await montar();

      await cuidado.mandarPrivado('c-1');
      await flushPromises();

      expect(cuidado.privados.value['c-1']).toBeUndefined();
    });

    it('com o comentário na lista e o botão negado: o cartão diz o motivo', async () => {
      recusar('too_old');
      const cuidado = await montar();
      lista([item('unread', { can_send_private: false })]);

      await cuidado.mandarPrivado('c-1');
      await flushPromises();

      expect(cuidado.privados.value['c-1']).toMatchObject({
        fase: 'recusou',
        erro: 'too_old',
      });
    });
  });

  it('trocar de alvo larga os avisos e as releituras pendentes', async () => {
    aceito();
    lista([item()]);
    const atual = ref(alvo);
    const cuidado = useCuidado(atual);
    await flushPromises();
    await cuidado.mandarPrivado('c-1');

    atual.value = { ...alvo, id: '1791' };
    await flushPromises();
    ComentariosIaAPI.getCuidado.mockClear();
    await vi.advanceTimersByTimeAsync(30000);

    expect(cuidado.privados.value).toEqual({});
    expect(ComentariosIaAPI.getCuidado).not.toHaveBeenCalled();
  });
});

describe('useCuidado: "Tentar de novo" para todos (#4010)', () => {
  const fila = (extra = {}) => ({
    queue: { waiting: 0, retrying: [], hours: 0, retried: 0, ...extra },
  });
  const escopos = [];
  const abrir = () => {
    const escopo = effectScope();
    escopos.push(escopo);
    return escopo.run(() => useCuidado(alvo));
  };

  beforeEach(() => {
    vi.clearAllMocks();
    vi.useFakeTimers();
  });
  afterEach(() => {
    escopos.splice(0).forEach(escopo => escopo.stop());
    vi.useRealTimers();
  });

  it('pede, lê o Painel de novo e acompanha até a fila acabar', async () => {
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({ data: painel(fila()) })
      .mockResolvedValueOnce({ data: painel(fila({ retrying: ['1', '2'] })) })
      .mockResolvedValue({ data: painel(fila({ retried: 2 })) });
    ComentariosIaAPI.mandarDeNovo.mockResolvedValue({ data: { queued: 2 } });
    const cuidado = abrir();
    await flushPromises();

    expect(await cuidado.mandarDeNovo()).toBe(true);
    expect(cuidado.painel.value.queue.retrying).toEqual(['1', '2']);

    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.cada);
    expect(cuidado.painel.value.queue.retried).toBe(2);

    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.devagar * 3);
    expect(ComentariosIaAPI.getCuidado).toHaveBeenCalledTimes(3);
  });

  // Quem a rede recusou: sem ler de novo, a tela sabe só que o servidor aceitou o pedido por estas pessoas.
  const recusadas = ['1', '2'].map(id => ({
    id,
    kind: 'failed',
    can_retry: true,
  }));
  const comRecusadas = () =>
    painel({ to_see: [...recusadas, { id: '3', kind: 'kept' }], ...fila() });

  it('o pedido foi aceito e a leitura falhou: as pessoas já aparecem na fila, o botão não gira, e a tela lê de novo sozinha', async () => {
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({ data: comRecusadas() })
      .mockRejectedValueOnce(new Error('rede'))
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValue({ data: painel(fila({ retried: 2 })) });
    ComentariosIaAPI.mandarDeNovo.mockResolvedValue({ data: { queued: 2 } });
    const cuidado = abrir();
    await flushPromises();

    expect(await cuidado.mandarDeNovo()).toBe(true);
    expect(cuidado.deNovo.value).toMatchObject({ indo: false, erro: null });
    expect(cuidado.painel.value.queue.retrying).toEqual(['1', '2']);
    expect(cuidado.painel.value.to_see.map(({ id }) => id)).toEqual(['3']);

    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.cada * 2);
    expect(cuidado.painel.value.queue).toMatchObject({
      retrying: [],
      retried: 2,
    });

    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.devagar * 3);
    expect(ComentariosIaAPI.getCuidado).toHaveBeenCalledTimes(4);
  });

  it('a lista mudou antes do toque, e a leitura falhou: vale quantas pessoas o servidor pôs na fila', async () => {
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({ data: comRecusadas() })
      .mockRejectedValue(new Error('rede'));
    ComentariosIaAPI.mandarDeNovo.mockResolvedValue({ data: { queued: 1 } });
    const cuidado = abrir();
    await flushPromises();
    await cuidado.mandarDeNovo();
    expect(cuidado.painel.value.queue.retrying).toHaveLength(1);
    expect(cuidado.painel.value.to_see.map(({ id }) => id)).toEqual(['3']);
  });

  it('um pedido ainda está indo, e o segundo é aceito sem leitura: a conta soma os dois', async () => {
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({
        data: painel({
          to_see: recusadas,
          ...fila({ retrying: ['8', '9', '1'] }),
        }),
      })
      .mockRejectedValue(new Error('rede'));
    ComentariosIaAPI.mandarDeNovo.mockResolvedValue({ data: { queued: 2 } });
    const cuidado = abrir();
    await flushPromises();
    await cuidado.mandarDeNovo();
    // A '1' já estava lá: conta uma vez.
    expect(cuidado.painel.value.queue.retrying).toEqual(['8', '9', '1', '2']);
  });

  it('uma leitura já mostrou o pedido na fila antes de ele responder: ninguém é contado duas vezes', async () => {
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({ data: comRecusadas() })
      .mockResolvedValueOnce({
        data: painel({
          to_see: [{ id: '4', kind: 'failed', can_retry: true }],
          ...fila({ retrying: ['1', '2'] }),
        }),
      })
      .mockRejectedValue(new Error('rede'));
    let aceitar;
    ComentariosIaAPI.mandarDeNovo.mockReturnValue(
      new Promise(resolve => {
        aceitar = resolve;
      })
    );
    const cuidado = abrir();
    await flushPromises();
    const pedido = cuidado.mandarDeNovo();
    await cuidado.relerSemErro();
    aceitar({ data: { queued: 2 } });
    expect(await pedido).toBe(true);
    expect(cuidado.painel.value.queue.retrying).toEqual(['1', '2']);
    // Quem chegou depois do toque não foi no pedido: continua esperando a dona.
    expect(cuidado.painel.value.to_see.map(({ id }) => id)).toEqual(['4']);
  });

  it.each(['mandarDeNovo', 'mandarATodos'])(
    '%s: ninguém mais espera, e a leitura falhou: a tela diz que não saiu, sem inventar envio',
    async pedido => {
      ComentariosIaAPI.getCuidado
        .mockResolvedValueOnce({ data: comRecusadas() })
        .mockRejectedValue(new Error('rede'));
      ComentariosIaAPI[pedido].mockRejectedValue(
        falha(422, { error: 'comment_not_found' })
      );
      const cuidado = abrir();
      await flushPromises();
      expect(await cuidado[pedido]()).toBe(false);
      expect(cuidado.deNovo.value).toMatchObject({
        indo: false,
        erro: 'meta_unavailable',
      });
      expect(cuidado.painel.value.to_see).toHaveLength(3);
      expect(cuidado.painel.value.queue.retrying).toEqual([]);
    }
  );

  it('o pedido foi aceito e nenhuma leitura funciona: a tela lê devagar, e a primeira que volta diz o que houve', async () => {
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({ data: comRecusadas() })
      .mockRejectedValue(new Error('rede'));
    ComentariosIaAPI.mandarDeNovo.mockResolvedValue({ data: { queued: 2 } });
    const cuidado = abrir();
    await flushPromises();
    await cuidado.mandarDeNovo();
    await vi.advanceTimersByTimeAsync(
      ESPERA_DA_FILA.cada * ESPERA_DA_FILA.depressa
    );
    expect(cuidado.deNovo.value.indo).toBe(false);

    ComentariosIaAPI.getCuidado.mockClear();
    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.devagar * 3);
    expect(ComentariosIaAPI.getCuidado).toHaveBeenCalledTimes(3);

    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: comRecusadas() });
    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.devagar);
    expect(cuidado.painel.value.queue.retrying).toEqual([]);
    expect(cuidado.painel.value.to_see).toHaveLength(3);
  });

  it('a conexão fica pendurada, sem resposta nem falha: o envio e a leitura terminam no prazo, e o botão volta', async () => {
    const semVolta = new Promise(() => {});
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({ data: comRecusadas() })
      .mockReturnValue(semVolta);
    ComentariosIaAPI.mandarDeNovo.mockReturnValueOnce(semVolta);
    const cuidado = abrir();
    await flushPromises();

    cuidado.mandarDeNovo();
    await vi.advanceTimersByTimeAsync(PRAZO_DA_CHAMADA_MS);
    expect(cuidado.deNovo.value).toMatchObject({ indo: false, erro: 'rede' });

    ComentariosIaAPI.mandarDeNovo.mockResolvedValue({ data: { queued: 2 } });
    cuidado.mandarDeNovo();
    await vi.advanceTimersByTimeAsync(PRAZO_DA_CHAMADA_MS);
    expect(cuidado.deNovo.value).toMatchObject({ indo: false, erro: null });
    expect(cuidado.painel.value.queue.retrying).toEqual(['1', '2']);
  });

  it('o agente lê os antigos e nenhuma leitura funciona: passados os 10 minutos, a tela solta quem ele não leu e para', async () => {
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({
        data: painel({
          care: 'on',
          read_old: true,
          read_old_at: new Date().toISOString(),
          to_see: [{ id: '1', kind: 'waiting' }],
          ...fila(),
        }),
      })
      .mockRejectedValue(new Error('rede'));
    const cuidado = abrir();
    const lendo = computed(() => lendoAgora(cuidado.naTela.value));
    await flushPromises();
    expect(lendo.value).toBe(1);

    await vi.advanceTimersByTimeAsync(12 * 60 * 1000);
    expect(lendo.value).toBe(0);
    ComentariosIaAPI.getCuidado.mockClear();
    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.devagar * 3);
    expect(ComentariosIaAPI.getCuidado).not.toHaveBeenCalled();
  });

  it('fila longa: depois das primeiras leituras, lê devagar; e para quando a tela fecha', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel(fila({ retrying: ['1'] })),
    });
    abrir();
    await flushPromises();
    await vi.advanceTimersByTimeAsync(
      ESPERA_DA_FILA.cada * ESPERA_DA_FILA.depressa
    );
    const depressa = ComentariosIaAPI.getCuidado.mock.calls.length;

    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.cada);
    expect(ComentariosIaAPI.getCuidado).toHaveBeenCalledTimes(depressa);
    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.devagar);
    expect(ComentariosIaAPI.getCuidado).toHaveBeenCalledTimes(depressa + 1);

    escopos.splice(0).forEach(escopo => escopo.stop());
    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.devagar * 3);
    expect(ComentariosIaAPI.getCuidado).toHaveBeenCalledTimes(depressa + 1);
  });

  it('com gente só esperando a vez, o número anda devagar; pausado, não', async () => {
    const esperando = fila({ waiting: 38, hours: 2 });
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel(esperando) });
    abrir();
    await flushPromises();
    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.cada);
    expect(ComentariosIaAPI.getCuidado).toHaveBeenCalledTimes(1);

    ComentariosIaAPI.getCuidado.mockResolvedValue({
      data: painel({ ...esperando, care: 'paused' }),
    });
    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.devagar * 5);
    expect(ComentariosIaAPI.getCuidado).toHaveBeenCalledTimes(2);
  });

  it('a tela fecha com uma leitura em andamento: nenhuma outra é armada', async () => {
    const [leitura, responder] = pendente();
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({ data: painel(fila({ retrying: ['1'] })) })
      .mockReturnValueOnce(leitura);
    abrir();
    await flushPromises();
    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.cada);

    escopos.splice(0).forEach(escopo => escopo.stop());
    responder({ data: painel(fila({ retrying: ['1'] })) });
    await vi.advanceTimersByTimeAsync(ESPERA_DA_FILA.devagar * 3);
    expect(ComentariosIaAPI.getCuidado).toHaveBeenCalledTimes(2);
  });

  it('a conexão venceu: lê o Painel, que traz o caminho para conectar, sem erro no botão', async () => {
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({ data: painel(fila()) })
      .mockResolvedValue({ data: painel({ status: 'needs_login' }) });
    ComentariosIaAPI.mandarDeNovo.mockRejectedValue(
      falha(422, { error: 'needs_login' })
    );
    const cuidado = abrir();
    await flushPromises();
    await cuidado.mandarDeNovo();

    expect(cuidado.deNovo.value.erro).toBeNull();
    expect(cuidado.painel.value.status).toBe('needs_login');
  });

  it('o pedido falha: o código que a tela explica, e o botão volta', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel(fila()) });
    ComentariosIaAPI.mandarDeNovo.mockRejectedValue(
      falha(422, { error: 'not_on' })
    );
    const cuidado = abrir();
    await flushPromises();

    expect(await cuidado.mandarDeNovo()).toBe(false);
    expect(cuidado.deNovo.value).toEqual({
      indo: false,
      erro: 'not_on',
      qual: 'mandarDeNovo',
    });
  });

  // #4039: o mesmo caminho para quem pediu o material.
  it('"Mandar para as pessoas": um pedido por vez, e o erro diz de que botão é', async () => {
    ComentariosIaAPI.getCuidado.mockImplementation(async () => ({
      data: painel(fila()),
    }));
    const [pedido, responder] = pendente();
    ComentariosIaAPI.mandarATodos.mockReturnValueOnce(pedido);
    const cuidado = abrir();
    await flushPromises();

    const primeiro = cuidado.mandarATodos();
    expect(await cuidado.mandarATodos()).toBe(false);
    responder({ data: { queued: 2 } });
    expect(await primeiro).toBe(true);
    expect(ComentariosIaAPI.mandarATodos).toHaveBeenCalledTimes(1);
    expect(ComentariosIaAPI.mandarATodos).toHaveBeenCalledWith(alvo);

    ComentariosIaAPI.mandarATodos.mockRejectedValue(new Error('rede'));
    await cuidado.mandarATodos();
    expect(cuidado.deNovo.value).toEqual({
      indo: false,
      erro: 'rede',
      qual: 'mandarATodos',
    });
  });

  it('a releitura que ficou para trás não apaga a fila que a mais nova mostrou', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValueOnce({
      data: painel(fila()),
    });
    ComentariosIaAPI.mandarATodos.mockResolvedValue({ data: { queued: 2 } });
    const cuidado = abrir();
    await flushPromises();

    // A leitura pedida ao abrir a confirmação demora na Meta; a de depois do pedido chega antes.
    const [velha, responder] = pendente();
    ComentariosIaAPI.getCuidado.mockReturnValueOnce(velha);
    const aoAbrir = cuidado.relerSemErro();
    ComentariosIaAPI.getCuidado.mockResolvedValueOnce({
      data: painel(fila({ retrying: ['1', '2'] })),
    });
    await cuidado.mandarATodos();
    responder({ data: painel(fila()) });

    expect(await aoAbrir).toBe(false);
    expect(cuidado.painel.value.queue.retrying).toEqual(['1', '2']);
  });

  it('o post promete? só o sim avisa, e a falha não é um não', async () => {
    ComentariosIaAPI.getCuidado.mockResolvedValue({ data: painel() });
    const cuidado = abrir();
    ComentariosIaAPI.promessa.mockResolvedValueOnce({
      data: { promises: true },
    });
    expect(await cuidado.promessa()).toBe(true);
    ComentariosIaAPI.promessa.mockResolvedValueOnce({
      data: { promises: false },
    });
    expect(await cuidado.promessa()).toBe(false);
    ComentariosIaAPI.promessa.mockRejectedValueOnce(new Error('rede'));
    expect(await cuidado.promessa()).toBeNull();
  });

  it('"Chamar no privado" que bateu no limite: não diz que chegou', async () => {
    const item = { id: 'c-1', can_send_private: true, private_at: null };
    ComentariosIaAPI.getCuidado
      .mockResolvedValueOnce({ data: painel({ to_see: [item], ...fila() }) })
      .mockResolvedValue({ data: painel(fila({ retrying: ['c-1'] })) });
    ComentariosIaAPI.mandarPrivado.mockResolvedValue({
      data: { queued: true },
    });
    const cuidado = abrir();
    await flushPromises();
    await cuidado.mandarPrivado(item);
    await vi.advanceTimersByTimeAsync(ESPERA_DO_PRIVADO.cada);

    expect(cuidado.privados.value['c-1']).toBeUndefined();
  });
});
