import { mount } from '@vue/test-utils';
import { createI18n } from 'vue-i18n';
import textos from 'dashboard/i18n/locale/pt_BR/pessoaProxima.json';
import SeloDePessoaProxima from '../SeloDePessoaProxima.vue';
import { primeiroNomeDoContato } from '../primeiroNome';

const montar = props =>
  mount(SeloDePessoaProxima, {
    props,
    global: {
      plugins: [
        createI18n({
          legacy: false,
          locale: 'pt_BR',
          messages: { pt_BR: textos },
        }),
      ],
    },
  });

describe('SeloDePessoaProxima', () => {
  it('só aparece para quem a conta marcou', () => {
    expect(montar({ contact: { relacao: 'proxima' } }).text()).toBe(
      'Pessoa próxima'
    );
    [null, {}, { relacao: 'interessado' }].forEach(contact =>
      expect(montar({ contact }).find('[data-selo-proxima]').exists()).toBe(
        false
      )
    );
  });

  it('na lista mostra o nome curto, e o leitor de tela ouve o inteiro', () => {
    const w = montar({ contact: { relacao: 'proxima' }, curto: true });
    expect(w.find('[aria-hidden="true"]:not([class])').text()).toBe('Próxima');
    expect(w.find('.sr-only').text()).toBe('Pessoa próxima');
  });
});

describe('primeiroNomeDoContato', () => {
  it.each([
    ['Ana Souza', 'Ana'],
    ['🌸 Ana Souza', 'Ana'],
    ['李 伟', '李'],
    ['🌸', '🌸'],
    ['', ''],
  ])('%s', (name, esperado) => {
    expect(primeiroNomeDoContato({ name })).toBe(esperado);
  });

  it('perfil sem nome de exibição: o @ do Instagram', () => {
    expect(
      primeiroNomeDoContato({
        name: '',
        additional_attributes: { social_instagram_user_name: 'ana.souza' },
      })
    ).toBe('ana.souza');
  });

  it('nome que é só telefone sai inteiro', () => {
    expect(
      primeiroNomeDoContato({
        name: '+5511987654321',
        phone_number: '+5511987654321',
      })
    ).toBe('+55 11 98765-4321');
  });
});
