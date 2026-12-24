import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import MeusSegurosAPI from 'dashboard/api/meusSeguros';
import { useAlert } from 'dashboard/composables';
import MandarSeguros from '../../components/meusSeguros/MandarSeguros.vue';
import { cpfEnquantoDigita } from '../../meusSeguros/cpf';
import { quandoFoi } from '../../meusSeguros/quando';
import { erroHttp } from '../carteira/apoio';

// O botão "Mandar seguros para Marina" (#4145), com o texto de verdade em pt_BR.
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/meusSeguros', () => ({
  default: { ver: vi.fn(), mandar: vi.fn(), cancelar: vi.fn() },
}));

withFullI18n('pt_BR');

const AGORA = Math.floor(Date.now() / 1000);
const PRONTO = {
  aparece: true,
  nome: 'Marina',
  faltaDado: false,
  peloMeu: null,
  ultimo: null,
};
const abrir = async (dados, props) => {
  MeusSegurosAPI.ver.mockResolvedValue({ data: { ...PRONTO, ...dados } });
  const w = mount(MandarSeguros, {
    props: { pessoaId: 7, ...props },
  });
  await flushPromises();
  return w;
};
const botao = w => w.get('[data-meus-seguros] button');

beforeEach(() => vi.clearAllMocks());

it('manda em um toque e mostra que saiu', async () => {
  const w = await abrir();
  expect(botao(w).text()).toBe('Mandar seguros para Marina');
  MeusSegurosAPI.mandar.mockResolvedValue({
    data: {
      ...PRONTO,
      ultimo: { como: 'enviado', quando: AGORA },
      abrir: null,
    },
  });
  await botao(w).trigger('click');
  await flushPromises();
  expect(MeusSegurosAPI.mandar).toHaveBeenCalledWith(7, {});
  expect(useAlert).toHaveBeenCalledWith('Link enviado');
  expect(w.get('[data-meus-seguros="estado"]').text()).toContain(
    'Enviado hoje'
  );
  expect(w.text()).toContain('Mandar de novo');
});

it('na conversa, o pedido diz qual está aberta; sem nome na ficha, o texto não inventa um', async () => {
  const w = await abrir({ nome: null }, { conversaId: 31 });
  expect(MeusSegurosAPI.ver).toHaveBeenCalledWith(7, { conversa: 31 });
  expect(botao(w).text()).toBe('Mandar seguros para o cliente');
  MeusSegurosAPI.mandar.mockResolvedValue({ data: PRONTO });
  await botao(w).trigger('click');
  await flushPromises();
  expect(MeusSegurosAPI.mandar).toHaveBeenCalledWith(7, { conversa: 31 });
});

it('sem modelo aprovado, abre o WhatsApp de quem atende e não diz que enviou', async () => {
  const janela = { location: { href: '' }, close: vi.fn() };
  const open = vi.spyOn(window, 'open').mockReturnValue(janela);
  const w = await abrir({ peloMeu: 'fora_da_janela' });
  expect(w.text()).toContain('Marina não escreve há mais de 24 horas.');
  MeusSegurosAPI.mandar.mockResolvedValue({
    data: {
      ...PRONTO,
      peloMeu: 'fora_da_janela',
      ultimo: { como: 'criado', quando: AGORA },
      abrir: 'https://wa.me/5511900000000?text=oi',
    },
  });
  await botao(w).trigger('click');
  await flushPromises();
  expect(janela.location.href).toBe('https://wa.me/5511900000000?text=oi');
  expect(useAlert).not.toHaveBeenCalled();
  expect(w.text()).toContain('Mensagem pronta hoje');
  expect(w.text()).toContain('Mandar pelo meu WhatsApp');
  open.mockRestore();
});

it('sem dado para conferir, pede o CPF ali mesmo e manda em seguida', async () => {
  const w = await abrir({ faltaDado: true });
  await botao(w).trigger('click');
  expect(w.text()).toContain('Qual é o CPF de Marina?');
  await w.get('input').setValue('10020030000');
  MeusSegurosAPI.mandar.mockRejectedValueOnce(
    erroHttp(422, { error: 'cpf_invalido' })
  );
  await w.get('form').trigger('submit');
  await flushPromises();
  expect(MeusSegurosAPI.mandar).toHaveBeenCalledWith(7, {
    cpf: '100.200.300-00',
  });
  expect(w.text()).toContain('Confira o CPF. Tem algum número errado.');

  MeusSegurosAPI.mandar.mockResolvedValue({
    data: { ...PRONTO, ultimo: { como: 'enviado', quando: AGORA } },
  });
  await w.get('input').setValue('10020030088');
  await w.get('form').trigger('submit');
  await flushPromises();
  expect(w.find('form').exists()).toBe(false);
  expect(w.text()).toContain('Enviado hoje');
});

it('cancelar fica no menu', async () => {
  const w = await abrir({ ultimo: { como: 'aberto', quando: AGORA } });
  expect(w.text()).toContain('Marina abriu hoje');
  expect(w.text()).not.toContain('Cancelar link');
  await w.get('[aria-label="Mais opções"]').trigger('click');
  MeusSegurosAPI.cancelar.mockResolvedValue({ data: PRONTO });
  const cancelar = w
    .findAll('button')
    .find(item => item.text() === 'Cancelar link');
  await cancelar.trigger('click');
  await flushPromises();
  expect(MeusSegurosAPI.cancelar).toHaveBeenCalledWith(7);
  expect(botao(w).text()).toBe('Mandar seguros para Marina');
});

it('não aparece sem seguro na página nem quando a leitura falha', async () => {
  const sem = await abrir({ aparece: false });
  expect(sem.find('[data-meus-seguros]').exists()).toBe(false);
  MeusSegurosAPI.ver.mockRejectedValue(erroHttp(404));
  const falhou = mount(MandarSeguros, { props: { pessoaId: 8 } });
  await flushPromises();
  expect(falhou.find('[data-meus-seguros]').exists()).toBe(false);
});

it('o CPF ganha pontos ao digitar, e o quando fala como gente', () => {
  expect(cpfEnquantoDigita('10020')).toBe('100.20');
  expect(cpfEnquantoDigita('100200300889')).toBe('100.200.300-88');
  const agora = new Date(2026, 11, 24, 15, 0);
  const em = (...partes) => new Date(...partes).getTime() / 1000;
  expect(quandoFoi(em(2026, 11, 24, 14, 32), 'pt-BR', agora)).toEqual([
    'HOJE',
    { hora: '14:32' },
  ]);
  expect(quandoFoi(em(2026, 11, 23, 9, 5), 'pt-BR', agora)[0]).toBe('ONTEM');
  expect(quandoFoi(em(2025, 11, 3), 'pt-BR', agora)).toEqual([
    'DIA',
    { data: '3 de dezembro de 2025' },
  ]);
});
