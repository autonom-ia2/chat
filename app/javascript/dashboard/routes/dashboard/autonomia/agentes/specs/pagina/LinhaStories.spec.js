import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import LinhaStories from '../../components/pagina/LinhaStories.vue';

// #4011 — a linha só diz o que o agente faz com story: não há botão, para quem gerencia ou para quem só vê.
withFullI18n('pt_BR');

describe('LinhaStories', () => {
  it('diz os três casos com o nome do agente, sem botão', () => {
    const linha = mount(LinhaStories, { props: { nome: 'Clara' } });

    expect(linha.find('h3').text()).toBe('Stories do Instagram');
    expect(linha.findAll('li').map(item => item.text())).toEqual([
      'Quem responde ao seu story: Clara vê o story e responde.',
      'Quem marca você num story: Clara agradece elogios, uma vez por dia. Reclamação vai para a sua equipe.',
      'Pessoa próxima: se for conversa pessoal, Clara não responde e avisa a sua equipe.',
    ]);
    expect(linha.find('button').exists()).toBe(false);
  });
});
