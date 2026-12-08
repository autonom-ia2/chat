<script setup>
import { computed } from 'vue';
import MensagemFinal from './MensagemFinal.vue';
import { SO_SEGUIDOR } from './caminhoDoPrivado';
import { nomeDoAutor } from './redes';
import { NOMES } from './quemResponde';

// #3489: a confirmação do "Chamar no privado", numa voz só: quem comentou e o quê, como a mensagem chega (com a cara de uma
// conversa do Instagram), o que aparece no comentário e que depois de mandado não dá para apagar. Tudo vem do Painel
// (`data`) e do comentário (`item`), sem pedir nada ao servidor. No "só para quem me segue", a primeira mensagem é o convite
// com o botão; a mensagem vem depois que a pessoa segue. O Painel não traz foto da Página: sem ela, só o nome da caixa.
const props = defineProps({
  // O Painel do servidor.
  data: { type: Object, required: true },
  // O comentário que vai receber o privado.
  item: { type: Object, required: true },
});

const KEY = 'META_ADS_COMMENTS_AI.ON.SEND_PRIVATE.DIALOG';
const seguidor = computed(() => props.data.delivery === SO_SEGUIDOR);
const nome = computed(() => nomeDoAutor(props.item));
const mensagem = computed(() =>
  seguidor.value ? props.data.path_texts?.opening : props.data.message
);
const botao = computed(() => {
  if (!seguidor.value) return props.data.button || null;
  const titulo = props.data.path_texts?.opening_button;
  return titulo ? { title: titulo } : null;
});
const arquivo = computed(() =>
  seguidor.value ? null : props.data.file || null
);
const frase = computed(() => props.data.phrases?.[0]);
// O nome da caixa da rede onde o comentário chegou (a Página que vai mandar).
const caixa = computed(
  () =>
    (props.data.responders || []).find(
      rede => rede.network === props.item.network
    )?.caixa
);
</script>

<template>
  <div data-ia-private-preview class="flex flex-col gap-4">
    <!-- A barrinha de arrastar do celular: só enfeita; fechar é "Voltar". -->
    <span
      class="mx-auto -mb-2 h-1 w-10 rounded-full bg-n-slate-6 sm:hidden"
      aria-hidden="true"
    />
    <h3
      data-ia-private-title
      class="m-0 text-base font-medium leading-6 text-n-slate-12"
    >
      {{
        arquivo
          ? $t(`${KEY}.TITLE_FILE`, { material: arquivo.name, nome })
          : $t(`${KEY}.TITLE`, { nome })
      }}
    </h3>
    <p data-ia-private-commented class="m-0 text-sm text-n-slate-11">
      {{ $t(`${KEY}.COMMENTED`, { nome, comentario: item.text }) }}
    </p>
    <div v-if="mensagem" class="flex flex-col gap-2">
      <p class="m-0 text-sm font-medium text-n-slate-12">
        {{ $t(`${KEY}.ARRIVES`) }}
      </p>
      <div
        data-ia-private-frame
        class="flex flex-col gap-2 rounded-2xl bg-n-alpha-1 p-3 ring-1 ring-inset ring-n-weak"
      >
        <div class="flex flex-col">
          <span
            v-if="caixa"
            class="text-sm font-semibold leading-5 text-n-slate-12"
          >
            {{ caixa }}
          </span>
          <span class="text-xs text-n-slate-11">
            {{ $t(`${KEY}.CHANNEL`, { rede: NOMES[item.network] }) }}
          </span>
        </div>
        <MensagemFinal
          :message="mensagem"
          :button="botao"
          :file="arquivo"
          direto
          cheio
        />
      </div>
    </div>
    <p
      v-if="frase"
      data-ia-private-phrase
      class="m-0 text-sm leading-5 text-n-slate-12"
    >
      {{ $t(`${KEY}.IN_COMMENT`, { frase }) }}
    </p>
    <p v-if="data.writes" class="m-0 text-xs text-n-slate-11">
      {{ $t(`${KEY}.MAY_CHANGE`) }}
    </p>
    <p class="m-0 text-sm text-n-slate-11">
      {{ $t(`${KEY}.NO_UNDO`) }}
    </p>
  </div>
</template>
