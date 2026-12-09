import { withFullI18n } from 'test-i18n';
import { mount } from '@vue/test-utils';
import MusicaDeEspera from '../MusicaDeEspera.vue';

withFullI18n();

// #3512: a música que aparece é a salva na caixa, mesmo enquanto uma nova é preparada ou falha no envio.
describe('MusicaDeEspera', () => {
  const montar = props =>
    mount(MusicaDeEspera, {
      props: { nomeDoArquivo: 'jingle.mp3', duracao: '1:30', ...props },
    });

  it.each(['preparando', 'erro_envio', 'erro_formato'])(
    'com a própria salva, %s continua mostrando a própria',
    situacao => {
      const texto = montar({ situacao, propria: true }).text();

      expect(texto).toContain('jingle.mp3');
    }
  );

  it('sem a própria salva, mostra a padrão durante o envio', () => {
    const texto = montar({ situacao: 'preparando', propria: false }).text();

    expect(texto).not.toContain('jingle.mp3');
  });
});
