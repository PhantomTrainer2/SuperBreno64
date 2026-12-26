class_name LayeredImages
extends Resource
## As camadas de um Texture2DArray. A textura so guarda as imagens na placa de video, que o
## jogo nao tem quando prepara os arquivos sem janela.

@export var images: Array[Image] = []


func make_texture() -> Texture2DArray:
	var texture := Texture2DArray.new()
	texture.create_from_images(images)
	return texture
