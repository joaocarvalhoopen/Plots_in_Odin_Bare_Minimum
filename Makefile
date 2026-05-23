all:
	odin build . -out:plots_test.exe -o:speed

clean:
	rm -f ./plots_test.exe

run:
	./plots_test.exe
