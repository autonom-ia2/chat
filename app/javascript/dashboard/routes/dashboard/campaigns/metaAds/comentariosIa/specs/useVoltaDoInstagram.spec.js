import { nextTick, reactive, ref } from 'vue';
import { useVoltaDoInstagram } from '../useVoltaDoInstagram';

const rota = reactive({ query: {} });
const replace = vi.fn(({ query }) => {
  rota.query = query;
});
vi.mock('vue-router', () => ({
  useRoute: () => rota,
  useRouter: () => ({ replace }),
}));

// #4093: a volta do login do Instagram, lida do endereço uma vez só.
describe('useVoltaDoInstagram', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    rota.query = {};
  });

  it('lê a volta, tira só ela do endereço e continua valendo na tela', async () => {
    rota.query = { conexao: 'ok', perfil: 'instagram-3' };
    const { conexao } = useVoltaDoInstagram(() => 'a');
    await nextTick();

    expect(replace).toHaveBeenCalledWith({ query: { perfil: 'instagram-3' } });
    expect(conexao.value).toBe('ok');
  });

  it('valor que não é nosso não vira aviso', () => {
    rota.query = { conexao: 'qualquer' };
    const { conexao } = useVoltaDoInstagram(() => 'a');
    expect(conexao.value).toBe('');
    expect(replace).not.toHaveBeenCalled();
  });

  it('trocou de conversa ou de perfil: a volta era do outro', async () => {
    const alvo = ref(1);
    rota.query = { conexao: 'nao_deu' };
    const { conexao } = useVoltaDoInstagram(() => alvo.value);
    alvo.value = 2;
    await nextTick();
    expect(conexao.value).toBe('');
  });

  it('o link da equipe (?liberou=1) fica no endereço', () => {
    rota.query = { liberou: '1' };
    expect(useVoltaDoInstagram(() => 'a').liberou.value).toBe(true);
    expect(replace).not.toHaveBeenCalled();
  });
});
