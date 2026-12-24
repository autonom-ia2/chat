import { createApp } from 'vue';
import { createI18n } from 'vue-i18n';
import App from '../meus_seguros/App.vue';
import messages from '../meus_seguros/i18n';
import { applyBrandColor } from '../public_booking_v2/helpers/brand';
import '../meus_seguros/assets/tailwind.scss';

// O servidor já escolheu o idioma e pôs os dados da corretora no HTML: a página monta sem esperar outro pedido.
const raiz = document.getElementById('app');
const pagina = JSON.parse(raiz.dataset.pagina);
applyBrandColor(pagina.marca.cor);

createApp(App, pagina)
  .use(
    createI18n({
      legacy: false,
      locale: document.documentElement.lang.replace('-', '_'),
      fallbackLocale: 'en',
      messages,
    })
  )
  .mount(raiz);
