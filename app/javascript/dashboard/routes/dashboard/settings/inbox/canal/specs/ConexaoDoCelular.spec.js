import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import QRCode from 'qrcode';
import WahaInboxAPI from 'dashboard/api/wahaInbox';
import { guardarVolta } from 'dashboard/routes/dashboard/autonomia/agentes/utils/voltaAoAgente';
import ConexaoDoCelular from '../ConexaoDoCelular.vue';

withFullI18n('pt_BR');
vi.mock('qrcode', () => ({
  default: { toDataURL: vi.fn(() => Promise.resolve('data:qr')) },
}));

const rota = vi.hoisted(() => ({ params: { accountId: 1 }, query: {} }));
const push = vi.hoisted(() => vi.fn());
vi.mock('vue-router', async original => ({
  ...(await original()),
  useRoute: () => rota,
  useRouter: () => ({ push }),
}));
vi.mock('dashboard/composables/store', async () => {
  const { computed } = await vi.importActual('vue');
  return {
    useStore: () => ({ dispatch: vi.fn(() => Promise.resolve()) }),
    useMapGetter: nome =>
      computed(() => (nome === 'accounts/getAccount' ? () => ({}) : 1)),
  };
});

// #4147 — o fim da reconexão pelo QR Code.
describe('ConexaoDoCelular', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    vi.spyOn(WahaInboxAPI, 'trazida').mockResolvedValue({
      data: { disponivel: true, queda: { de: 1766500000, ate: 1766507200 } },
    });
  });
  afterEach(() => {
    vi.useRealTimers();
    window.sessionStorage.clear();
    rota.query = {};
  });

  const reconectar = async () => {
    vi.spyOn(WahaInboxAPI, 'connection')
      .mockResolvedValueOnce({ data: { status: 'awaiting_scan' } })
      .mockResolvedValueOnce({ data: { status: 'awaiting_scan', qr: 'a' } })
      .mockResolvedValue({ data: { status: 'connected' } });
    const tela = mount(ConexaoDoCelular, {
      props: {
        inbox: { id: 5, name: 'Loja', waha_desconectada_desde: 1766500000 },
        estado: 'caiu',
      },
      global: { stubs: { ConexaoPorQr: true } },
    });
    await flushPromises();
    await vi.advanceTimersByTimeAsync(3000);
    await vi.waitFor(() => expect(QRCode.toDataURL).toHaveBeenCalled());
    await flushPromises();
    await vi.advanceTimersByTimeAsync(3000);
    await flushPromises();
    return tela;
  };

  it('quem veio do agente volta a ele, e as conversas que faltaram ficam embaixo', async () => {
    guardarVolta({ conta: 1, passo: 'conectar', id: 7, nome: 'Clara' });
    rota.query = { de: 'agente' };
    const tela = await reconectar();
    expect(tela.get('[data-conexao="pronto"]').text()).toContain(
      'Clara já pode responder por ele.'
    );
    expect(tela.find('[data-trazer="secao"]').exists()).toBe(true);
    // Desce até a conexão ao abrir, e de novo quando o QR Code chega.
    expect(tela.emitted('mostrar')).toHaveLength(2);
    await tela.get('[data-voltar-ao-agente]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'autonomia_agent_panel',
      params: { accountId: 1, agentId: 7 },
      query: { opcao: 'seguro' },
    });
  });

  it('pelo menu, o convite de trazer as conversas continua na frente', async () => {
    guardarVolta({ conta: 1, passo: 'conectar', id: 7, nome: 'Clara' });
    const tela = await reconectar();
    expect(tela.find('[data-trazer="convite"]').exists()).toBe(true);
    expect(tela.find('[data-voltar-ao-agente]').exists()).toBe(false);
    expect(tela.emitted('mostrar')).toBeUndefined();
  });
});
