<script setup>
// #3651 — "Pedir ajuda à equipe": o mesmo botão em toda a jornada de conectar, com o mecanismo do Adicionar canal
// (#3649). Abre o e-mail pronto, com a conta, o canal, o número e o que aconteceu já escritos; como o e-mail pode não
// abrir, o endereço aparece em seguida, com o botão de copiar. Sem endereço na instalação, leva à Central de Ajuda.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { soDigitosDoTelefone } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import AvisoDoEndereco from '../adicionar/AvisoDoEndereco.vue';
import { abrirEmail } from '../adicionar/abrirEmail';
import BotaoDaJornada from './BotaoDaJornada.vue';
import { ehDoOficial } from './jornada';

const props = defineProps({
  // Chave em CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA.MOTIVO: o que aconteceu, para a equipe não precisar perguntar.
  motivo: { type: String, required: true },
  // O canal, quando já existe.
  caixa: { type: Object, default: null },
  numero: { type: String, default: '' },
  rotulo: { type: String, default: '' },
  // Um link discreto no pé do quadro, em vez de botão.
  discreto: { type: Boolean, default: false },
  principal: { type: Boolean, default: false },
  // #3651 PR 2: o pedido é do WhatsApp oficial. Com o canal criado, o tipo vem dele.
  oficial: { type: Boolean, default: false },
  // O endereço que recebe as mensagens da Meta, quando é ele que falta: a equipe confere sem precisar perguntar.
  enderecoDasMensagens: { type: String, default: '' },
  // Onde estão o assunto, a abertura e os motivos (ASSUNTO, INTRO, MOTIVO.*), quando a tela tem os dela (#3669).
  // Vazio: os da jornada de conectar.
  prefixo: { type: String, default: '' },
  // #3703 — fora de Canais (a Cotação): as linhas que descrevem o que está com problema, no lugar das do canal e do
  // número. Com o `prefixo`, o mesmo botão e o mesmo e-mail pronto servem a qualquer tela (decisão 9).
  linhas: { type: Array, default: null },
  // #3731 — sobre o fundo escuro (o topo da lista de canais): o link e o aviso do endereço em branco.
  noEscuro: { type: Boolean, default: false },
});

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const globalConfig = useMapGetter('globalConfig/get');
const currentUser = useMapGetter('getCurrentUser');
const getAccount = useMapGetter('accounts/getAccount');

const endereco = computed(
  () => globalConfig.value?.whatsappConnectionHelpEmail?.trim() || ''
);
const pediu = ref(false);
const doOficial = computed(() => props.oficial || ehDoOficial(props.caixa));
const raiz = computed(
  () =>
    props.prefixo ||
    `CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA${doOficial.value ? '.OFICIAL' : ''}`
);
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const ta = (chave, valores) => t(`${raiz.value}.${chave}`, valores);

// As linhas do canal: o nome e o número, quando já existem.
const linhasDoCanal = digitos => [
  props.caixa
    ? t('CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA.CANAL', {
        nome: props.caixa.name,
        id: props.caixa.id,
      })
    : t('CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA.SEM_CANAL'),
  ...(digitos
    ? [
        t('CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA.NUMERO', {
          numero: `+${digitos}`,
        }),
      ]
    : []),
  ...(props.enderecoDasMensagens
    ? [
        t('CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA.ENDERECO_DAS_MENSAGENS', {
          endereco: props.enderecoDasMensagens,
        }),
      ]
    : []),
];

const pedir = () => {
  const conta = route.params.accountId;
  if (!endereco.value) {
    router.push({ name: 'central_de_ajuda', params: { accountId: conta } });
    return;
  }
  const digitos = soDigitosDoTelefone(
    props.numero ||
      props.caixa?.waha_phone_number ||
      props.caixa?.phone_number ||
      ''
  );
  const linhas = [
    ta('INTRO'),
    '',
    t('CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA.O_QUE', {
      // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      motivo: t(
        `${props.prefixo || 'CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA'}.MOTIVO.${props.motivo}`
      ),
    }),
    t('CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA.CONTA', {
      nome: getAccount.value(Number(conta))?.name || '',
      conta,
    }),
    ...(props.linhas ? props.linhas : linhasDoCanal(digitos)),
    t('CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA.QUEM', {
      quem: currentUser.value?.available_name || currentUser.value?.name || '',
    }),
  ];
  const assunto = ta('ASSUNTO', { conta });
  // O "+" do número e as quebras de linha só chegam inteiros codificados.
  abrirEmail(
    `mailto:${endereco.value}?subject=${encodeURIComponent(assunto)}&body=${encodeURIComponent(linhas.join('\r\n'))}`
  );
  pediu.value = true;
};

const texto = computed(
  () => props.rotulo || t('CANAIS_DE_ATENDIMENTO.CONECTAR.AJUDA.BOTAO')
);
</script>

<template>
  <div
    data-pedir-ajuda-a-equipe
    class="flex flex-col items-start gap-3"
    :class="{ 'w-full sm:w-auto': !discreto }"
  >
    <!-- Quem tem o próprio botão (a Cotação, com o AgenteBotao do módulo) usa este espaço; o e-mail pronto é o mesmo. -->
    <slot name="botao" :pedir="pedir" :texto="texto">
      <button
        v-if="discreto"
        type="button"
        data-pedir-ajuda
        class="inline-flex items-start gap-1.5 px-1 py-2.5 text-base font-semibold underline rounded-lg text-start min-h-11 underline-offset-4 focus-visible:outline focus-visible:outline-2"
        :class="
          noEscuro
            ? 'text-white hover:text-white/80 focus-visible:outline-white'
            : 'text-n-blue-11 hover:text-n-blue-12 focus-visible:outline-n-blue-11'
        "
        @click="pedir"
      >
        <!-- #3832: o rótulo pode quebrar em duas linhas no celular; o ícone fica na primeira e o texto à esquerda. -->
        <span
          class="i-lucide-life-buoy size-4 mt-1 shrink-0"
          aria-hidden="true"
        />
        {{ texto }}
      </button>
      <BotaoDaJornada
        v-else
        data-pedir-ajuda
        class="w-full sm:w-auto"
        icone="i-lucide-life-buoy"
        :secundario="!principal"
        :rotulo="texto"
        @click="pedir"
      />
    </slot>
    <AvisoDoEndereco v-if="pediu" :endereco="endereco" :no-escuro="noEscuro" />
  </div>
</template>
